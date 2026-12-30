# The module has an intentionally narrower access policy than the rest of Desk.
# Admin/CEO/subject status alone does not grant access to results.
module FeedbackAssessmentAccess
  def self.create?(user)
    user.present? && user.is_manager == true && user.hr?
  end

  def self.results?(user)
    user.present? && user.is_manager == true && (user.hr? || user.procurement?)
  end

  def self.export?(user)
    create?(user)
  end

  def self.fill?(user, assessment)
    user.present? && assessment.filler_id == user.id
  end
end
