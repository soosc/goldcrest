# Keys for Active Record encryption, which keeps tokens such as Google Calendar's encrypted in the database. Each comes
# from its environment variable when set, and otherwise from SECRET_KEY_BASE, so changing SECRET_KEY_BASE without
# setting them means everyone connects Google Calendar again.
encryption = Rails.application.config.active_record.encryption
%w[ primary_key deterministic_key key_derivation_salt ].each do |name|
  encryption[name.to_sym] = ENV["ACTIVE_RECORD_ENCRYPTION_#{name.upcase}"].presence ||
    Rails.application.key_generator.generate_key("active_record_encryption/#{name}", 32).unpack1("H*")
end
