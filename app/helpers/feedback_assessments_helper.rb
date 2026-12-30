module FeedbackAssessmentsHelper
  def feedback_type_label(form_type)
    FeedbackAssessmentQuestionnaire::TYPES.fetch(form_type)[:label]
  end

  def feedback_relationship_label(form)
    FeedbackAssessmentQuestionnaire::RELATIONSHIPS[form.reviewer_relationship] || "مشخص نشده"
  end

  def feedback_name(user)
    user.name.presence || "کاربر ##{user.id}"
  end

  def feedback_score(score)
    score.nil? ? "—" : number_with_precision(score, precision: 2, strip_insignificant_zeros: true)
  end

  def feedback_percent(numerator, denominator)
    denominator.to_i.zero? ? 0 : (100.0 * numerator / denominator).round
  end

  def feedback_status_label(form, reviewer: false)
    return "ثبت نهایی شده" if form.submitted?
    reviewer && form.status_key == "draft" ? "پیش‌نویس" : "در انتظار پاسخ"
  end

  def feedback_filter_params
    params.permit(:period_id, :title, :subject_id, :filler_id, :form_type, :status).to_h
  end

  def feedback_date(time)
    time ? time.in_time_zone.strftime("%Y-%m-%d · %H:%M") : "—"
  end
end
