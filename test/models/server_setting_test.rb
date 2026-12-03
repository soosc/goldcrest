require "test_helper"

class ServerSettingTest < ActiveSupport::TestCase
  test "starts out transcribing on the server, and stays one row" do
    settings = ServerSetting.current

    assert_equal "server", settings.transcription_location
    assert_not settings.transcribe_on_desktop?
    assert_equal settings, ServerSetting.current
    assert_equal 1, ServerSetting.count
  end

  test "only knows the two places to transcribe" do
    settings = ServerSetting.current

    assert_not settings.update(transcription_location: "somewhere")
  end

  test "the server always takes audio when it transcribes, and Macs send it only if the admin says so" do
    settings = ServerSetting.current

    settings.update!(transcription_location: "server", desktop_uploads_audio: false)
    assert settings.accepts_audio?

    settings.update!(transcription_location: "desktop", desktop_uploads_audio: true)
    assert settings.accepts_audio?

    settings.update!(desktop_uploads_audio: false)
    assert_not settings.accepts_audio?
  end
end
