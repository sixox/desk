# The module has an intentionally narrower access policy than the rest of Desk.
# CEO inherits former Procurement-manager access; VC and admin alone have no results access.
module FeedbackAssessmentAccess
  def self.create?(user)
    user.present? && user.is_manager == true && user.hr?
  end

  def self.results?(user)
    user.present? && (user.ceo? || (user.is_manager == true && user.hr?))
  end

  def self.export?(user)
    create?(user)
  end

  def self.fill?(user, assessment)
    user.present? && assessment.filler_id == user.id
  end
end
