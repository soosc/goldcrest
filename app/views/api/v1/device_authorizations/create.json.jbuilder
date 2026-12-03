json.device_code @authorization.device_code
json.user_code @authorization.display_code
json.verification_url device_approval_url
json.verification_url_complete device_approval_url(code: @authorization.display_code)
json.expires_in DeviceAuthorization::LIFETIME.to_i
json.interval DeviceAuthorization::POLL_INTERVAL.to_i
