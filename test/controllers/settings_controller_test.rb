require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  test "only admins see or change the settings" do
    sign_in_as users(:two)

    get settings_path
    assert_response :not_found

    patch settings_path, params: { server_setting: { transcription_location: "desktop" } }
    assert_response :not_found
    assert_not ServerSetting.current.transcribe_on_desktop?
  end

  test "an admin moves transcription to the desktop and keeps audio on the Macs" do
    sign_in_as users(:one)

    get settings_path
    assert_response :success
    assert_select "input[type=radio][value=server][checked]"

    patch settings_path, params: { server_setting: { transcription_location: "desktop", desktop_uploads_audio: "0" } }

    assert_redirected_to settings_path
    settings = ServerSetting.current
    assert settings.transcribe_on_desktop?
    assert_not settings.desktop_uploads_audio?
  end

  test "shows what's wrong with a bad setting" do
    sign_in_as users(:one)

    patch settings_path, params: { server_setting: { transcription_location: "somewhere" } }

    assert_response :unprocessable_content
  end

  test "an admin can set and clear retention" do
    sign_in_as users(:one)

    patch settings_path, params: { server_setting: { retention_days: "30" } }
    assert_redirected_to settings_path
    assert_equal 30, ServerSetting.current.retention_days

    patch settings_path, params: { server_setting: { retention_days: "0" } }
    assert_response :unprocessable_content
    assert_equal 30, ServerSetting.current.retention_days

    patch settings_path, params: { server_setting: { retention_days: "" } }
    assert_redirected_to settings_path
    assert_nil ServerSetting.current.retention_days
  end
end
