class SatisfactionSurveyResponse < ApplicationRecord
  belongs_to :satisfaction_survey_period, inverse_of: :responses
  belongs_to :user, optional: true
  attr_readonly :satisfaction_survey_period_id, :user_id, :respondent_name, :answers
  validates :user_id, presence: true, on: :create
  validates :user_id, uniqueness: { scope: :satisfaction_survey_period_id }, on: :create
  validate :validate_answers

  # Only known question codes and valid scalar values are accepted.
  # Blank answers and an explicit decision not to answer remain distinct.
  def self.normalize_answers(questions, input)
    raise ArgumentError, "Invalid answer data." unless input.is_a?(Hash)
    questions.each_with_object({}) do |question, output|
      code = question.fetch("code")
      raw = input[code]
      next if raw.nil? || raw == ""
      raise ArgumentError, "Invalid answer for #{code}." unless raw.is_a?(String) || raw.is_a?(Integer)
      if question.fetch("kind") == "rating"
        value = raw.to_s
        raise ArgumentError, "Invalid rating for #{code}." unless %w[1 2 3 4 5 skip].include?(value)
        output[code] = value == "skip" ? value : value.to_i
      else
        raise ArgumentError, "Invalid text for #{code}." unless raw.is_a?(String)
        value = raw.strip
        raise ArgumentError, "Written responses must be at most 5,000 characters." if value.length > 5000
        output[code] = value unless value.empty?
      end
    end
  end

  private

  def validate_answers
    return unless satisfaction_survey_period
    normalized = self.class.normalize_answers(satisfaction_survey_period.questions, answers)
    errors.add(:answers, "contain invalid or unknown values") unless normalized == answers
  rescue ArgumentError => e
    errors.add(:answers, e.message)
  end
end
