class MembersController < ApplicationController
  before_action :authenticate_user!, only: %i[
    show
    edit_description update_description
    edit_personal_details update_personal_details
    update_personnel_contact upload_personnel_document update_document_applicability
    download_personnel_document delete_personnel_document
  ]

  def show
    @user = User.find(params[:id])

    @can_view_personnel = personnel_access?(@user)
    @can_edit_personnel = current_user == @user
    @can_view_attendance = current_user == @user || current_user.admin?
    if @can_view_personnel
      response.headers["Cache-Control"] = "private, no-store"
      @personnel_documents = @user.member_documents.with_attached_files.index_by(&:category)
    end

    @fillers_grouped = fillers_grouped_by_year_and_period(@user)

    @kpi_lists =
      if @user.procurement? && @user.is_manager?
        KpiList.where(department: "COO")
      elsif @user.admin?
        KpiList.where(department: "IT")
      elsif [10, 16, 31].include?(@user.id)
        KpiList.where(department: "logestic")
      elsif @user.ceo?
        KpiList.where(department: "Board of Directors")
      elsif @user.id == 17
        KpiList.where(department: "Strategy & Dev")
      else
        KpiList.where(department: @user.role)
      end

    # ----------------------------
    # Payslips + live calendar
    # ----------------------------

    if @can_view_attendance
      @user_archives = SalaryArchive.includes(:shamsi_month)
        .where(user_id: @user.id).references(:shamsi_month)
        .order("shamsi_months.start_at DESC")

      @months = @user_archives.map(&:shamsi_month).compact.uniq
      @latest_archive = @user_archives.first
      @latest_month = @latest_archive&.shamsi_month
      @selected_month = @months.find { |m| m.id == params[:month_id].to_i } || @latest_month
      @selected_archive = @user_archives.find { |archive| archive.shamsi_month_id == @selected_month&.id }
      @selected_accounting_confirmed = @selected_archive.present? &&
        (@selected_archive.accounting_confirmed_at.present? || @selected_archive.accounting_confirmed == true)

      @calendar_today = Time.use_zone("Asia/Tehran") { Time.zone.today }
      # Shamsi months are stored with Gregorian start/end dates. Do not select
      # the previous month just because the current month's archive is not built.
      @calendar_month = ShamsiMonth.where("start_at <= ? AND end_at >= ?", @calendar_today.end_of_day, @calendar_today.beginning_of_day)
                                    .order(start_at: :desc, id: :desc).first
      @calendar = MemberAttendanceCalendar.new(user: @user, month: @calendar_month, today: @calendar_today)
    end
  end

  def update_personnel_contact
    return head :forbidden unless current_user.id.to_s == params[:id].to_s
    attrs = params.require(:user).permit(:personnel_address, :mobile_num)
    address = attrs[:personnel_address].to_s.strip
    mobile = attrs[:mobile_num].to_s.strip
    # Permit partial completion; an empty field is displayed as still missing.
    if address.length > 2000 || mobile.length > 40
      return redirect_to member_path(current_user, anchor: "personnel"), alert: "طول نشانی یا شماره همراه بیش از حد مجاز است."
    end

    if current_user.update(personnel_address: address, mobile_num: mobile)
      redirect_to member_path(current_user, anchor: "personnel"), notice: "اطلاعات تماس ذخیره شد.", status: :see_other
    else
      redirect_to member_path(current_user, anchor: "personnel"), alert: current_user.errors.full_messages.to_sentence
    end
  end

  def upload_personnel_document
    return head :forbidden unless current_user.id.to_s == params[:id].to_s
    category = params[:category].to_s
    return head :bad_request unless MemberDocument::CATEGORIES.key?(category)
    uploads = Array(params[:files]).reject(&:blank?)
    if uploads.empty? || uploads.size > MemberDocument::MAX_FILES ||
       uploads.any? { |file| !valid_personnel_upload?(file, category) }
      return redirect_to member_path(current_user, anchor: "personnel"),
        alert: "فایل معتبر انتخاب کنید (تصویر یا PDF، حداکثر ۱۰ مگابایت برای هر فایل)."
    end

    current_user.with_lock do
      document = current_user.member_documents.find_or_initialize_by(category: category)
      if document.files.count + uploads.size > MemberDocument::MAX_FILES
        return redirect_to member_path(current_user, anchor: "personnel"), alert: "حداکثر ۲۰ فایل برای هر مدرک قابل ثبت است."
      end

      document.not_applicable = false
      document.save!
      # attach appends, instead of replacing existing attachments.
      document.files.attach(uploads) || raise(ActiveRecord::RecordInvalid.new(document))
    end
    redirect_to member_path(current_user, anchor: "personnel"), notice: "مدرک با موفقیت ثبت شد.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    redirect_to member_path(current_user, anchor: "personnel"), alert: error.record.errors.full_messages.to_sentence
  end

  def update_document_applicability
    return head :forbidden unless current_user.id.to_s == params[:id].to_s
    category = params[:category].to_s
    return head :bad_request unless MemberDocument::OPTIONAL.include?(category)

    current_user.with_lock do
      document = current_user.member_documents.find_or_initialize_by(category: category)
      document.update!(not_applicable: ActiveModel::Type::Boolean.new.cast(params[:not_applicable]))
    end
    redirect_to member_path(current_user, anchor: "personnel"), notice: "وضعیت مدرک ذخیره شد.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    redirect_to member_path(current_user, anchor: "personnel"), alert: error.record.errors.full_messages.to_sentence
  end

  def download_personnel_document
    user = User.find(params[:id])
    return head :forbidden unless personnel_access?(user)
    attachment = personnel_attachment(user)
    blob = attachment.blob
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    image_preview = params[:preview] == "1" && attachment.record.category == "portrait" &&
      %w[image/jpeg image/png image/webp].include?(blob.content_type)
    # Stream via the authenticated action, never expose an Active Storage signed
    # blob link for these sensitive personnel documents.
    send_data blob.download, filename: blob.filename.to_s,
      type: image_preview ? blob.content_type : "application/octet-stream",
      disposition: image_preview ? "inline" : "attachment"
  end

  def delete_personnel_document
    return head :forbidden unless current_user.id.to_s == params[:id].to_s
    attachment = personnel_attachment(current_user)
    attachment.purge_later
    redirect_to member_path(current_user, anchor: "personnel"), notice: "فایل حذف شد.", status: :see_other
  end

  def edit_description
  end

  def update_description
    respond_to do |format|
      if current_user.update(about: params[:user][:about])
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(
            "member-description",
            partial: "members/member_description",
            locals: { user: current_user }
          )
        end
      end
    end
  end

  def edit_personal_details
  end

  def update_personal_details
    respond_to do |format|
      if current_user.update(user_personal_info_params)
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(
            "member-personal-details",
            partial: "members/member_personal_details",
            locals: { user: current_user }
          )
        end
      end
    end
  end

  

  def signatures
    @users = User.all
  end

  def update_signatures
    @users = User.all

    signatures_params.each do |user_id, signature|
      user = User.find(user_id)
      user.signature.attach(signature) if signature
    end

    redirect_to root_path, notice: "Signatures updated successfully."
  end

  private

  def personnel_access?(user)
    current_user == user || current_user.admin? || (current_user.hr? && current_user.is_manager?)
  end

  def personnel_attachment(user)
    ActiveStorage::Attachment.where(record_type: "MemberDocument", name: "files",
      record_id: user.member_documents.select(:id)).find(params[:attachment_id])
  end

  def valid_personnel_upload?(file, category)
    return false unless file.is_a?(ActionDispatch::Http::UploadedFile)
    return false unless file.size.positive? && file.size <= MemberDocument::MAX_BYTES
    mime = Marcel::MimeType.for(file.tempfile)
    file.tempfile.rewind
    MemberDocument.types_for(category).include?(mime)
  end

  def user_personal_info_params
    params.require(:user).permit(:first_name, :last_name)
  end

  def signatures_params
    params.require(:signatures).permit!
  end

  def fillers_grouped_by_year_and_period(user)
    user.assessment_forms_as_user
        .select(:year, :period, :filler_id)
        .includes(:filler)
        .distinct
        .group_by { |form| [form.year, form.period] }
  end

  # ------------------------------------------------------------
  # ✅ Same data-prep logic as SalaryArchivesController#manager_review
  # but for ONE user + ONE month (used in profile hours table)
  # ------------------------------------------------------------
  def build_month_context_for_user!(user_id, shamsi_month)
    user_ids = [user_id]

    @profile_month = shamsi_month
    @profile_archive = SalaryArchive.includes(:days).find_by(
      user_id: user_id,
      shamsi_month_id: shamsi_month.id
    )

    remote_days = RemoteDay.where(
      user_id: user_ids,
      date: shamsi_month.start_at.to_date..shamsi_month.end_at.to_date
    )
    @remote_days_by_user_date =
      remote_days.group_by(&:user_id).transform_values { |rows| rows.index_by(&:date) }

    # ✅ NEW: Global remote days for this shamsi_month (applies to ALL users)
    @global_remote_dates = fetch_global_remote_dates(shamsi_month)

    overtime_entries = OvertimeEntry.where(
      user_id: user_ids,
      date: shamsi_month.start_at.to_date..shamsi_month.end_at.to_date
    )
    @overtime_by_user_date =
      overtime_entries.group_by(&:user_id).transform_values { |rows| rows.group_by(&:date) }

    manual_entries = ManualEntry.where(
      user_id: user_ids,
      occurred_at: shamsi_month.start_at.beginning_of_day..shamsi_month.end_at.end_of_day
    )
    @manual_by_user_date = build_manual_map(manual_entries)

    @off_dates = shamsi_month.off_dates.to_set
    @weekday_fa = %w[یکشنبه دوشنبه سه‌شنبه چهارشنبه پنجشنبه جمعه شنبه]

    @vacation_info_by_user_date = build_vacation_info_map(user_ids, shamsi_month)

    @fmt_hours = lambda do |minutes|
      m = minutes.to_i
      return 0 if m <= 0
      q = (m / 15.0).round
      (q * 0.25)
    end
  end

  # ✅ NEW: read from shamsi_month_remote_days table
  def fetch_global_remote_dates(shamsi_month)
    ShamsiMonthRemoteDay
      .where(shamsi_month_id: shamsi_month.id)
      .pluck(:day)
      .map(&:to_date)
      .to_set
  end

  # ---------- helpers copied/adapted from SalaryArchivesController ----------

  def build_vacation_info_map(user_ids, shamsi_month)
    start_t = shamsi_month.start_at.beginning_of_day
    end_t   = shamsi_month.end_at.end_of_day

    vacations = Vacation
      .where(user_id: user_ids)
      .where("start_at <= ? AND end_at >= ?", end_t, start_t)
      .select(:id, :user_id, :hourly, :start_at, :end_at, :confirm, :details, :comment)

    map = Hash.new { |h, k| h[k] = {} }

    vacations.each do |v|
      confirmed = (v.confirm != false)

      if v.hourly
        d = v.start_at.to_date
        last = v.end_at.to_date
        while d <= last
          day_start = [v.start_at, d.beginning_of_day].max
          day_end   = [v.end_at,   d.end_of_day].min
          minutes = ((day_end - day_start) / 60).round

          if minutes > 0
            map[v.user_id][d] = {
              vacation_id: v.id,
              kind: :hourly,
              minutes: minutes,
              confirmed: confirmed,
              details: v.details.to_s,
              comment: v.comment.to_s
            }
          end

          d += 1.day
        end
      else
        (v.start_at.to_date..v.end_at.to_date).each do |d2|
          map[v.user_id][d2] = {
            vacation_id: v.id,
            kind: :daily,
            minutes: 0,
            confirmed: confirmed,
            details: v.details.to_s,
            comment: v.comment.to_s
          }
        end
      end
    end

    map
  end

  def build_manual_map(manual_entries)
    map = Hash.new { |h, k| h[k] = {} }

    manual_entries.each do |m|
      d = m.occurred_at.to_date
      map[m.user_id][d] ||= {}
      if m.is_entry
        map[m.user_id][d][:entry] = m
      else
        map[m.user_id][d][:exit] = m
      end
    end

    map
  end

  def build_mission_context_for_user!(user_id, shamsi_month)
    start_date = shamsi_month.start_at.to_date
    end_date   = shamsi_month.end_at.to_date

    missions = Mission
      .where(user_id: user_id)
      .where("start_at <= ? AND end_at >= ?", end_date, start_date)
      .order(:start_at, :end_at)

    missions_by_date = Hash.new { |hash, key| hash[key] = [] }

    missions.each do |mission|
      mission_start =
        [mission.start_at.to_date, start_date].max

      mission_end =
        [mission.end_at.to_date, end_date].min

      (mission_start..mission_end).each do |date|
        missions_by_date[date] << mission
      end
    end

    @mission_by_user_date ||= {}
    @mission_by_user_date[user_id] = missions_by_date
  end
end