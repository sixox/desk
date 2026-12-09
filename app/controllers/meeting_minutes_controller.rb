class MeetingMinutesController < ApplicationController
  before_action :authenticate_user!
  before_action :require_manager!
  before_action :prevent_caching
  before_action :set_meeting_minute, only: %i[show download_attachment download_comment_attachment]

  def index
    @query = params[:q].to_s.strip
    @sort = %w[newest oldest created].include?(params[:sort]) ? params[:sort] : "newest"
    @per_page = %w[10 20 50].include?(params[:per_page]) ? params[:per_page].to_i : 20

    scope = MeetingMinute.all
    if @query.present?
      term = "%#{MeetingMinute.sanitize_sql_like(@query.downcase)}%"
      scope = scope.where(
        "LOWER(COALESCE(meeting_minutes.title, '')) LIKE :term OR LOWER(COALESCE(meeting_minutes.participants, '')) LIKE :term",
        term: term
      )
    end

    @total_count = MeetingMinute.count
    @filtered_count = scope.count
    scope = case @sort
            when "oldest"
              scope.order(Arel.sql("CASE WHEN meeting_minutes.meeting_date IS NULL THEN 1 ELSE 0 END ASC"), meeting_date: :asc, id: :asc)
            when "created"
              scope.order(created_at: :desc, id: :desc)
            else
              scope.order(Arel.sql("CASE WHEN meeting_minutes.meeting_date IS NULL THEN 1 ELSE 0 END ASC"), meeting_date: :desc, id: :desc)
            end

    @meeting_minutes = scope.includes(:created_by).with_attached_attachments
                            .page(params[:page]).per(@per_page)
  end

  def show
    @comments = @meeting_minute.comments.includes(:user).with_attached_files
                               .order(created_at: :desc, id: :desc)
  end

  def new
    @meeting_minute = MeetingMinute.new
  end

  def create
    @meeting_minute = MeetingMinute.new(meeting_minute_params)
    @meeting_minute.created_by = current_user

    if @meeting_minute.save
      redirect_to meeting_minute_path(@meeting_minute), notice: "Meeting minutes saved.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  # Do not expose public signed blob links for manager-only records.
  def download_attachment
    attachment = @meeting_minute.attachments.find(params[:attachment_id])
    stream_attachment(attachment)
  end

  def download_comment_attachment
    comment = @meeting_minute.comments.find(params[:comment_id])
    attachment = comment.files.find(params[:attachment_id])
    stream_attachment(attachment)
  end

  private

  def require_manager!
    head :forbidden unless current_user.is_manager == true
  end

  def prevent_caching
    response.headers["Cache-Control"] = "private, no-store"
  end

  def set_meeting_minute
    @meeting_minute = MeetingMinute.find(params[:meeting_minute_id] || params[:id])
  end

  def meeting_minute_params
    params.fetch(:meeting_minute, ActionController::Parameters.new)
          .permit(:meeting_date, :title, :participants, attachments: [])
  end

  # Stream storage chunks through this authenticated endpoint rather than
  # redirecting to a transferable Active Storage URL or reading the whole file.
  def stream_attachment(attachment)
    blob = attachment.blob
    response.headers["Content-Type"] = "application/octet-stream"
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(
      disposition: "attachment", filename: blob.filename.to_s
    )
    response.headers["Content-Length"] = blob.byte_size.to_s
    response.headers["X-Content-Type-Options"] = "nosniff"
    self.response_body = Enumerator.new do |stream|
      blob.download { |chunk| stream << chunk }
    end
  end
end
