class SatisfactionFormsController < ApplicationController
  before_action :authenticate_user!
  before_action :prevent_survey_cache
  before_action :require_results_access!, only: :result
  before_action :require_named_access!, only: :individual
  before_action :require_hr_manager!, only: %i[manage create_period close_period]

  def index
    @active_period = SatisfactionSurveyPeriod.active.first
    @own_responses = SatisfactionSurveyResponse.where(user_id: current_user.id)
      .includes(:satisfaction_survey_period).order(created_at: :desc)
    @active_response = @own_responses.find { |r| r.satisfaction_survey_period_id == @active_period&.id }
    @archive_groups = SatisfactionArchiveAnswer.where(user_id: current_user.id)
      .order(:legacy_question_id, :legacy_form_id).group_by { |row| [row.year, row.period] }
  end

  def survey
    @period = SatisfactionSurveyPeriod.find(params[:period_id])
    @response = @period.responses.find_by(user_id: current_user.id)
    return head :forbidden unless @period.active? || @response.present?
    @answers = @response&.answers || {}
  end

  def submit
    @period = SatisfactionSurveyPeriod.find(params[:period_id])
    @period.with_lock do
      unless @period.active?
        return redirect_to satisfaction_forms_path, alert: "This survey period is closed.", status: :see_other
      end
      if @period.responses.exists?(user_id: current_user.id)
        return redirect_to survey_satisfaction_forms_path(period_id: @period.id), alert: "You already submitted this survey.", status: :see_other
      end
      raw = params[:survey_answers] || ActionController::Parameters.new
      raise ArgumentError, "Invalid answer data." unless raw.is_a?(ActionController::Parameters)
      # Read only this period's known fields; never accept a user ID or a response ID.
      allowed = @period.questions.map { |q| q.fetch("code") }
      @answers = SatisfactionSurveyResponse.normalize_answers(@period.questions, raw.slice(*allowed).to_unsafe_h)
      @period.responses.create!(user: current_user, respondent_name: current_user.name, answers: @answers)
    end
    redirect_to survey_satisfaction_forms_path(period_id: @period.id), notice: "Your survey was submitted.", status: :see_other
  rescue ActiveRecord::RecordNotUnique
    redirect_to survey_satisfaction_forms_path(period_id: @period.id), alert: "You already submitted this survey.", status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    @answers ||= {}
    flash.now[:alert] = e.is_a?(ArgumentError) ? e.message : "Your survey could not be saved."
    render :survey, formats: [:html], status: :unprocessable_entity
  end

  # The previous endpoint is deliberately read-only now, even for managers.
  def update_all
    redirect_to satisfaction_forms_path, alert: "Historical surveys are archived and cannot be changed.", status: :see_other
  end

  def result
    load_result_selection
    if @selected_period
      # No user names or IDs are selected for the aggregate result.
      answer_sets = @selected_period.responses.pluck(:answers)
      @respondent_count = answer_sets.size
      @result_rows = @selected_period.questions.map do |question|
        values = answer_sets.map { |answers| answers[question.fetch("code")] }
        if question.fetch("kind") == "text"
          { question: question, written_count: values.count(&:present?) }
        else
          { question: question, counts: (1..5).to_h { |n| [n, values.count(n)] },
            declined: values.count("skip"), blank: values.count(&:nil?) }
        end
      end
    elsif @archive_scope
      @respondent_count = @archive_scope.where.not(answer: nil).distinct.count(:user_id)
      @archive_rows = @archive_scope.group(:legacy_question_id, :category, :question, :answer).count
        .group_by { |(key, _count)| key.first }.sort_by(&:first).map do |_id, entries|
          first = entries.first.first
          counts = entries.to_h { |(key, count)| [key.last, count] }
          { category: first[1], question: first[2], counts: counts }
        end
    end
  end

  def individual
    load_result_selection
    if @selected_period
      @individual_rows = @selected_period.responses.order(:respondent_name, :id).page(params[:page]).per(15)
    elsif @archive_scope
      @individual_rows = @archive_scope.where.not(answer: nil).order(:respondent_name, :legacy_question_id, :legacy_form_id).page(params[:page]).per(50)
    end
  end

  def manage
    @periods = SatisfactionSurveyPeriod.order(year: :desc, half: :desc)
    @active_period = SatisfactionSurveyPeriod.active.first
  end

  def create_period
    if SatisfactionSurveyPeriod.active.exists?
      return redirect_to manage_satisfaction_forms_path, alert: "Close the active period before opening another.", status: :see_other
    end
    year = Integer(params[:year].to_s, 10)
    half = Integer(params[:half].to_s, 10)
    SatisfactionSurveyPeriod.create!(year: year, half: half, active_slot: 1,
      questions: SatisfactionSurveyPeriod::QUESTION_BANK, activated_by: current_user)
    redirect_to manage_satisfaction_forms_path, notice: "The new survey period is active for all users.", status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    redirect_to manage_satisfaction_forms_path, alert: "Choose a valid Persian year and half that has not already been opened. Only one period may be active.", status: :see_other
  end

  def close_period
    period = SatisfactionSurveyPeriod.find(params[:period_id])
    period.with_lock do
      period.update!(active_slot: nil, closed_at: Time.current) if period.active?
    end
    redirect_to manage_satisfaction_forms_path, notice: "The survey period is closed. Submitted answers are preserved.", status: :see_other
  end

  private

  def prevent_survey_cache
    response.headers["Cache-Control"] = "no-store, private"
  end

  def require_results_access!
    head :forbidden unless current_user.is_manager == true || current_user.admin?
  end

  def require_named_access!
    head :forbidden unless current_user.admin? || (current_user.hr? && current_user.is_manager == true)
  end

  def require_hr_manager!
    head :forbidden unless current_user.hr? && current_user.is_manager == true
  end

  def load_result_selection
    @periods = SatisfactionSurveyPeriod.order(year: :desc, half: :desc).to_a
    @archive_periods = SatisfactionArchiveAnswer.distinct.pluck(:year, :period)
      .sort_by { |year, half| [year || -1, half || -1] }.reverse
    if params[:archive_key].present?
      pair = @archive_periods.find { |year, half| archive_key(year, half) == params[:archive_key] }
      raise ActiveRecord::RecordNotFound unless pair
      @selected_archive = pair
    elsif params[:period_id].present?
      @selected_period = SatisfactionSurveyPeriod.find(params[:period_id])
    else
      @selected_period = @periods.first
      @selected_archive = @archive_periods.first unless @selected_period
    end
    if @selected_archive
      @archive_scope = SatisfactionArchiveAnswer.where(year: @selected_archive[0], period: @selected_archive[1])
    end
  end

  def archive_key(year, half)
    [year, half].map { |v| v.nil? ? "unknown" : v.to_s }.join(":")
  end
end
