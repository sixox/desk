class SalaryArchiveBuilder
  NORMAL_MIN  = 8 * 60
  THU_MIN     = 4 * 60
  MONTHLY_DEFICIT_THRESHOLD = 60

  def initialize(user:, shamsi_month:)
    @user  = user
    @month = shamsi_month
    @off_dates = @month.off_dates
    @profile = @user.salary_profile

    # preload manual entries for this month (used for overtime on off-days too)
    @manual_entries = @user.manual_entries
                          .where(occurred_at: @month.start_at.beginning_of_day..@month.end_at.end_of_day)
                          .to_a
    @manual_by_date = @manual_entries.group_by { |m| m.occurred_at.to_date }
  end

  def build!
    SalaryArchive.transaction do
      archive = SalaryArchive.find_or_initialize_by(user: @user, shamsi_month: @month)
      archive.status ||= :draft
      next archive if @month.finalized? || (archive.persisted? && (archive.confirmed? || archive.accounting_confirmed?))

      previous_pay_type = archive.pay_type_snapshot
      archive.pay_type_snapshot = @profile.pay_type
      archive.days.destroy_all if archive.persisted?

      rows = @profile.fixed? ? compute_days_fixed : compute_days_with_logs
      rows.each { |row| archive.days.build(row) }

      archive.total_work_minutes = rows.sum { |row| row[:work_minutes].to_i }
      archive.overtime_minutes = rows.sum { |row| row[:overtime_minutes].to_i }
      archive.deficit_minutes = rows.sum { |row| row[:deficit_minutes].to_i }
      if !@profile.hourly?
        archive.no_dificit = true
        archive.manual_deficit_minutes = 0
      elsif previous_pay_type.present? && previous_pay_type != @profile.pay_type
        archive.no_dificit = false
      end
      archive.manual_overtime_minutes = 0 if @profile.fixed?

      salary_total = @profile.total_salary.to_i
      hourly_wage = if @profile.actual_hourly? || salary_total.zero?
                      @profile.hourly_rate.to_f
                    else
                      salary_total / 192.0
                    end
      archive.bonus = (archive.total_overtime_minutes_final / 60.0 * hourly_wage * 1.4).round(2)
      penalty_minutes = archive.total_deficit_minutes_final
      penalty_minutes = 0 if penalty_minutes <= MONTHLY_DEFICIT_THRESHOLD
      archive.penalty = (penalty_minutes / 60.0 * hourly_wage).round(2)
      archive.save!
      archive
    end
  end

  private

  # --- WDMS action_time (NO timezone, NO conversion) ---
  def action_time_local(tx)
    raw = tx.raw_payload.is_a?(String) ? JSON.parse(tx.raw_payload) : tx.raw_payload
    Time.strptime(raw.fetch("action_time"), "%Y-%m-%d %H:%M:%S")
  end

  def compute_days_fixed
    rows = []
    each_month_day do |date|
      rows << base_row(date).merge(work_minutes: off_day?(date) ? 0 : required_minutes_for(date))
    end
    rows
  end

  def compute_days_with_logs
    rows = []

    txs = []
    if @user.wdms_employee_mapping
      emp = @user.wdms_employee_mapping.emp_code
      txs = WdmsTransaction.where(emp_code: emp)
                           .select { |t| in_month?(action_time_local(t)) }
    end

    # Compare local wall-clock times; preserve the manager review's explicit
    # manual entry/exit override instead of treating overrides as extra punches.
    device_by_date = Hash.new { |h, k| h[k] = [] }
    txs.each do |tx|
      time = action_time_local(tx)
      device_by_date[time.to_date] << time.strftime("%H:%M")
    end

    each_month_day do |date|
      clocks = device_by_date[date].sort
      manual = @manual_by_date.fetch(date, [])
      manual_in = manual.find(&:is_entry)&.occurred_at&.strftime("%H:%M")
      manual_out = manual.find { |entry| !entry.is_entry }&.occurred_at&.strftime("%H:%M")
      first_in = manual_in || clocks.first
      last_out = manual_out || (clocks.size >= 2 ? clocks.last : nil)
      # A single device punch plus a manual entry can form a complete pair.
      if clocks.size == 1 && manual_in && !manual_out && clocks.first > manual_in
        last_out = clocks.first
      end

      metrics = PayrollAttendance.metrics(
        date: date, first_in: first_in, last_out: last_out,
        off_day: off_day?(date), pay_type: @profile.pay_type
      )

      # Actual-hourly base pay always uses recorded presence; it never
      # receives invented scheduled hours or separate attendance overtime.
      if @profile.actual_hourly?
        rows << base_row(date).merge(first_in_at: first_in, last_out_at: last_out,
                                      work_minutes: metrics[:work])
        next
      end

      if off_day?(date)
        rows << base_row(date).merge(
          first_in_at: first_in, last_out_at: last_out,
          overtime_minutes: metrics[:overtime], work_minutes: metrics[:work],
          note: metrics[:overtime].positive? ? "اضافه‌کاری روز تعطیل" : nil
        )
        next
      end

      remote = @user.remote_days.find_by(date: date)
      if remote
        rejected = remote.confirmed == false
        rows << base_row(date).merge(
          work_minutes: rejected ? 0 : required_minutes_for(date),
          deficit_minutes: rejected && @profile.hourly? ? required_minutes_for(date) : 0,
          note: rejected ? "غیبت (رد Remote)" : "Remote"
        )
        next
      end

      rows << base_row(date).merge(
        first_in_at: first_in, last_out_at: last_out,
        work_minutes: metrics[:work], overtime_minutes: metrics[:overtime],
        deficit_minutes: metrics[:deficit],
        note: (!first_in || !last_out) && @profile.hourly? ? "غیبت" : nil
      )
    end

    rows
  end

  def base_row(date)
    {
      work_date: date,
      first_in_at: nil,
      last_out_at: nil,
      work_minutes: 0,
      overtime_minutes: 0,
      deficit_minutes: 0,
      manual_adjust_minutes: 0,
      note: nil
    }
  end

  def required_minutes_for(date)
    date.thursday? ? THU_MIN : NORMAL_MIN
  end

  def off_day?(date)
    date.friday? || @off_dates.include?(date)
  end

  def each_month_day(&block)
    (@month.start_at.to_date..@month.end_at.to_date).each(&block)
  end

  def in_month?(time)
    return false unless time
    d = time.to_date
    d >= @month.start_at.to_date && d <= @month.end_at.to_date
  end
end
