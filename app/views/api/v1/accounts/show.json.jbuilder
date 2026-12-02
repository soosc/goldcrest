json.email_address Current.user.email_address
json.api_token do
  json.name Current.api_token.name
  json.created_at Current.api_token.created_at
end
