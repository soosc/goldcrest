# A failure worth retrying later: a rate limit, a provider's server error or a network problem.
class Recording::TransientError < StandardError; end
