require "test_helper"

class TranscriptSegmentTest < ActiveSupport::TestCase
  test "timestamp" do
    assert_equal "00:00", TranscriptSegment.timestamp(0)
    assert_equal "01:15", TranscriptSegment.timestamp(75_000)
    assert_equal "1:01:15", TranscriptSegment.timestamp(3_675_000)
  end
end
