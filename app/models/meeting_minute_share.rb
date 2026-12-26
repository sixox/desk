class MeetingMinuteShare < ApplicationRecord
  belongs_to :meeting_minute, inverse_of: :shares
  belongs_to :user

  validates :user_id, uniqueness: { scope: :meeting_minute_id }
end
