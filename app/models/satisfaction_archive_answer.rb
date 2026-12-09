# Immutable snapshot of the original six-point survey records.
class SatisfactionArchiveAnswer < ApplicationRecord
  def readonly?
    true
  end
end
