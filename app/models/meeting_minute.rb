class MeetingMinute < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true
  has_many_attached :attachments
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :shares, class_name: "MeetingMinuteShare", inverse_of: :meeting_minute, dependent: :destroy

  # Use this scope for EVERY lookup that can expose meeting contents.
  scope :visible_to, ->(user) {
    if user&.is_manager?
      where(created_by_id: user.id).or(where(id: MeetingMinuteShare.where(user_id: user.id).select(:meeting_minute_id)))
    else
      none
    end
  }

  scope :shared_with, ->(user) { where(id: MeetingMinuteShare.where(user_id: user.id).select(:meeting_minute_id)) }
  scope :unread_for, ->(user) { where(id: MeetingMinuteShare.where(user_id: user.id, read_at: nil).select(:meeting_minute_id)) }

  def display_title
    title.presence || "Untitled meeting"
  end

  def owned_by?(user)
    user.present? && created_by_id == user.id
  end

  # The controller checks ownership before modifying recipients. Validate every
  # submitted ID against current managers; never trust the browser's options.
  # Existing receipts remain intact for recipients whose access is retained.
  def save_with_recipients!(raw_ids)
    submitted = Array(raw_ids).map(&:to_s).reject(&:blank?).uniq
    unless submitted.all? { |id| id.match?(/\A[1-9]\d*\z/) }
      invalid_recipients!
    end
    ids = User.where(is_manager: true, id: submitted).where.not(id: created_by_id).pluck(:id)
    invalid_recipients! unless ids.map(&:to_s).sort == submitted.sort

    if new_record?
      self.class.transaction do
        save!
        ids.each { |id| shares.create!(user_id: id) }
      end
    else
      with_lock do
        shares.where.not(user_id: ids).delete_all
        (ids - shares.pluck(:user_id)).each { |id| shares.create!(user_id: id) }
      end
    end
    shares.reset
  end

  # Preserve the first actual opening, rather than marking read on index or
  # overwriting it on every refresh. The condition makes concurrent opens safe.
  def mark_read_by!(user)
    return unless user&.is_manager?
    now = Time.current
    shares.where(user_id: user.id, read_at: nil).update_all(read_at: now, updated_at: now)
  end

  private

  def invalid_recipients!
    errors.add(:base, "Select managers from the available list.")
    raise ActiveRecord::RecordInvalid.new(self)
  end
end
