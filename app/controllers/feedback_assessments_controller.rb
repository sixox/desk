class FeedbackAssessmentsController < ApplicationController
  before_action :authenticate_user!
  before_action :prevent_assessment_caching
  after_action :prevent_assessment_caching
  before_action :require_assignment_manager, only: [:new, :create, :export]
  before_action :require_results_manager, only: [:results, :result]
  before_action :load_assigned_form, only: [:show, :update]

  def index
    @forms = FeedbackAssessment.assigned_to(current_user).includes(:subject, :feedback_assessment_period).order(submitted_at: :asc, created_at: :desc, id: :desc).to_a
    @pending_forms = @forms.reject(&:submitted?)
    @submitted_forms = @forms.select(&:submitted?)
    @period_groups = @forms.group_by(&:feedback_assessment_period).sort_by { |period, _| [period.created_at, period.id] }.reverse
  end

  # New period and first group of assignments share one screen.
  # An existing period is selected by ID, never by a user-entered title.
  def new
    @period = selected_creation_period || FeedbackAssessmentPeriod.new
    @assignments = [FeedbackAssessment.new(form_type: "general")]
    @batch_errors = []
    load_users
  end

  def create
    permitted = period_params
    @period = selected_creation_period || FeedbackAssessmentPeriod.new(title: permitted[:title], created_by: current_user)
    rows = assignment_rows(permitted[:assignments])
    batch = FeedbackAssessmentBatch.new(period: @period, actor: current_user, rows: rows)

    if batch.save
      notice = batch.assignments.any? ? "#{batch.assignments.size} فرم به دوره ارزیابی اختصاص یافت." : "دوره ارزیابی ایجاد شد."
      redirect_to results_feedback_assessments_path(period_id: @period.id), notice: notice, status: :see_other
    else
      @assignments = batch.assignments.presence || [FeedbackAssessment.new(form_type: "general")]
      @batch_errors = batch.errors
      load_users
      render :new, status: :unprocessable_entity
    end
  end

  # Submitted fillers receive a receipt only; individual scores and answers
  # remain accessible only via the restricted results actions.
  def show
  end

  def update
    if @assessment.submitted?
      return redirect_to feedback_assessment_path(@assessment), alert: "این ارزیابی قبلاً ثبت نهایی شده است.", status: :see_other
    end

    raw = params[:feedback_answers]
    values = if raw.nil?
               {}
             elsif raw.is_a?(ActionController::Parameters)
               raw.keys.to_h { |key| [key, raw[key]] }
             end
    intent = params[:intent].to_s
    unless %w[draft submit].include?(intent)
      return head :unprocessable_entity
    end

    ok = @assessment.record_response(
      actor: current_user, values: values, finalize: intent == "submit",
      missing_as_unobserved: params[:missing_as_unobserved] == "1",
      expected_version: params[:lock_version]
    )

    if ok
      message = intent == "submit" ? "ارزیابی با موفقیت ثبت نهایی شد." : "پیش‌نویس شما ذخیره شد."
      redirect_to feedback_assessment_path(@assessment), notice: message, status: :see_other
    elsif @assessment.submitted_at_in_database.present?
      redirect_to feedback_assessment_path(@assessment), alert: "این ارزیابی قبلاً ثبت نهایی شده است.", status: :see_other
    else
      render :show, status: :unprocessable_entity
    end
  end

  def results
    @period = selected_results_period
    @periods = FeedbackAssessmentPeriod.order(created_at: :desc, id: :desc)
    unless @period
      # Only period-level completion metadata is needed on the overview.
      totals = FeedbackAssessment.group(:feedback_assessment_period_id).count
      done = FeedbackAssessment.submitted.group(:feedback_assessment_period_id).count
      subjects = FeedbackAssessment.group(:feedback_assessment_period_id).distinct.count(:subject_id)
      @period_cards = @periods.map do |period|
        { period: period, assigned: totals.fetch(period.id, 0), submitted: done.fetch(period.id, 0),
          subjects: subjects.fetch(period.id, 0) }
      end
      return render :periods
    end

    load_users
    @forms = filtered_scope(@period).includes(:subject, :filler).order(created_at: :desc, id: :desc).to_a
    @summary = FeedbackAssessmentReport.summarize(@forms)
    @groups = FeedbackAssessmentReport.groups(@forms)
  end

  def result
    @assessment = FeedbackAssessment.submitted.includes(:subject, :filler).find(params[:id])
    @summary = FeedbackAssessmentReport.summarize([@assessment])
  end

  def export
    forms = filtered_scope(selected_results_period).submitted.includes(:subject, :filler).order(:title, :subject_id, :filler_id, :id).to_a
    send_data FeedbackAssessmentReport.csv(forms),
              filename: "assessment-360-#{Date.current.iso8601}.csv",
              type: "text/csv; charset=utf-8", disposition: "attachment"
  end

  private

  def prevent_assessment_caching
    response.headers["Cache-Control"] = "no-store, private, max-age=0"
    response.headers["Pragma"] = "no-cache"
  end

  def require_assignment_manager
    head :forbidden unless FeedbackAssessmentAccess.create?(current_user)
  end

  def require_results_manager
    head :forbidden unless FeedbackAssessmentAccess.results?(current_user)
  end

  def load_assigned_form
    @assessment = FeedbackAssessment.assigned_to(current_user).includes(:subject).find(params[:id])
  end

  def load_users
    @users = User.by_name
  end

  def find_period(id)
    raise ActiveRecord::RecordNotFound unless id.is_a?(String) && id.match?(/\A\d{1,18}\z/)
    FeedbackAssessmentPeriod.find(id)
  end

  def selected_creation_period
    return unless params[:period_id].present?
    find_period(params[:period_id])
  end

  def selected_results_period
    return find_period(params[:period_id]) if params[:period_id].present?
    # Old V1 bookmarks with a title still work after migration.
    return FeedbackAssessmentPeriod.find_by!(title: params[:title].to_s) if params[:title].present?
    nil
  end

  def period_params
    input = params.require(:feedback_period)
    raise ActionController::BadRequest unless input.is_a?(ActionController::Parameters)
    input.permit(:title, assignments: [:filler_id, :subject_id, :form_type, :reviewer_relationship])
  end

  def assignment_rows(raw)
    return [] if raw.nil?
    rows = raw.respond_to?(:to_h) && !raw.is_a?(Array) ? raw.to_h.values : raw
    raise ActionController::BadRequest unless rows.is_a?(Array) && rows.all? { |row| row.respond_to?(:to_h) }
    rows.map(&:to_h).reject do |row|
      row["filler_id"].blank? && row["subject_id"].blank? &&
        row["reviewer_relationship"].blank? && (row["form_type"].blank? || row["form_type"] == "general")
    end
  end

  def filtered_scope(period = nil)
    scope = period ? period.feedback_assessments : FeedbackAssessment.all
    %i[subject_id filler_id].each do |key|
      next if params[key].blank?
      id = params[key].to_s
      scope = id.match?(/\A\d{1,18}\z/) ? scope.where(key => id.to_i) : scope.none
    end
    if params[:form_type].present?
      type = params[:form_type].to_s
      scope = FeedbackAssessmentQuestionnaire::TYPES.key?(type) ? scope.where(form_type: type) : scope.none
    end
    case params[:status].to_s
    when "submitted" then scope.submitted
    when "pending" then scope.pending
    else scope
    end
  end
end
