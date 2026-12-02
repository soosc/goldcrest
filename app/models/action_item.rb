class ActionItem < ApplicationRecord
  DESCRIPTION_LENGTH = 1_000
  OWNER_LENGTH = 200

  belongs_to :recording

  validates :description, presence: true, length: { maximum: DESCRIPTION_LENGTH }
  validates :owner, length: { maximum: OWNER_LENGTH }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :transcript_at_ms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
end
