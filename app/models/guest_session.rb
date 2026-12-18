# @impl GUEST_COLLABORATION.access
class GuestSession < ApplicationRecord
  belongs_to :engagement
end
