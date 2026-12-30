require "csv"

module FeedbackAssessmentReport
  # Only final submissions count. No rating is invented for unanswered or
  # unobserved items. Each numeric rating has the same weight.
  def self.summarize(assessments)
    submitted = assessments.select(&:submitted?)
    competency = {}
    all_scores = []
    common_scores = []
    not_observed = 0
    question_total = 0

    submitted.each do |assessment|
      answers = assessment.answers
      assessment.questions.each do |question|
        value = answers[question.fetch("code")]
        key = [question.fetch("audience"), question.fetch("competency")]
        group = competency[key] ||= { audience: key[0], label: key[1], scores: [], not_observed: 0, total: 0 }
        group[:total] += 1
        question_total += 1
        if %w[1 2 3 4 5].include?(value)
          score = value.to_i
          all_scores << score
          common_scores << score if key[0] == "general"
          group[:scores] << score
        else
          group[:not_observed] += 1
          not_observed += 1
        end
      end
    end

    {
      assigned: assessments.size,
      submitted: submitted.size,
      pending: assessments.size - submitted.size,
      raters: submitted.map(&:filler_id).uniq.size,
      mean: mean(all_scores),
      common_mean: mean(common_scores),
      rated: all_scores.size,
      common_rated: common_scores.size,
      not_observed: not_observed,
      total: question_total,
      competencies: competency.values.map do |group|
        group.except(:scores).merge(mean: mean(group[:scores]), rated: group[:scores].size)
      end
    }
  end

  def self.mean(scores)
    scores.empty? ? nil : (scores.sum.to_f / scores.length).round(2)
  end

  def self.groups(assessments)
    assessments.group_by { |form| [form.subject_id, form.feedback_assessment_period_id] }.map do |(subject_id, period_id), forms|
      { subject_id: subject_id, subject: forms.first.subject, title: forms.first.title, period_id: period_id, forms: forms, summary: summarize(forms), rater_groups: by_relationship(forms) }
    end.sort_by { |group| [group[:subject].name.to_s, group[:title]] }
  end

  def self.by_relationship(assessments)
    order = FeedbackAssessmentQuestionnaire::RELATIONSHIPS.keys + [nil]
    assessments.select(&:submitted?).group_by(&:reviewer_relationship).sort_by { |key, _| order.index(key) || order.length }.map do |key, forms|
      { label: FeedbackAssessmentQuestionnaire::RELATIONSHIPS[key] || "مشخص نشده", summary: summarize(forms) }
    end
  end

  # Long-format CSV: one row per question in a submitted assignment, with
  # separate score and observation fields so unobserved answers never become 0.
  CSV_HEADERS = [
    "شناسه فرم", "عنوان ارزیابی", "شناسه ارزیابی‌شونده", "ارزیابی‌شونده",
    "شناسه ارزیاب", "ارزیاب", "گروه ارزیاب", "نوع فرم", "نسخه پرسشنامه",
    "کد سؤال", "شایستگی", "مخاطب", "رفتار", "امتیاز (۱ تا ۵)",
    "پاسخ", "زمان ثبت نهایی"
  ].freeze

  def self.csv(assessments)
    "\uFEFF" + CSV.generate(force_quotes: true) do |csv|
      csv << CSV_HEADERS
      assessments.select(&:submitted?).each do |assessment|
        answers = assessment.answers
        assessment.questions.each do |question|
          value = answers[question.fetch("code")]
          numeric = %w[1 2 3 4 5].include?(value)
          row = [
            assessment.id, assessment.title, assessment.subject_id, assessment.subject.name,
            assessment.filler_id, assessment.filler.name,
            FeedbackAssessmentQuestionnaire::RELATIONSHIPS[assessment.reviewer_relationship] || "مشخص نشده",
            FeedbackAssessmentQuestionnaire::TYPES.fetch(assessment.form_type)[:label],
            assessment.questionnaire_version, question["code"], question["competency"],
            FeedbackAssessmentQuestionnaire::AUDIENCE_LABELS.fetch(question["audience"]),
            question["text"], numeric ? value.to_i : nil,
            numeric ? FeedbackAssessmentQuestionnaire::RATINGS.fetch(value) : "مشاهده نکردم / مرتبط نیست",
            assessment.submitted_at.in_time_zone.iso8601
          ]
          csv << row.map { |cell| safe_cell(cell) }
        end
      end
    end
  end

  # CSV escaping alone does not stop Excel formula execution.
  def self.safe_cell(value)
    return value unless value.is_a?(String)
    value.match?(/\A(?:[\t\r\n]|[[:space:]]*[=+\-@])/) ? "'#{value}" : value
  end
end
