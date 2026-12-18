# @impl REPEAT_COLLABORATION.notifications
class NotificationsController < ApplicationController
  include StudioAccess

  def index
    @recipient = @studio.memberships.find_by!(user: Current.user)
    @inbox = Notification.for_member(@studio, Current.user)
    @mentions = request.path.end_with?("/mentions")
    @inbox = @mentions ? @inbox.mentions : @inbox.fyi
    @inbox_path = @mentions ? mentions_studio_notifications_path(@studio) : studio_notifications_path(@studio)
    @preferences_path = preferences_studio_notifications_path(@studio)
    @tab = (!@mentions && params[:tab] == "activity") ? "activity" : "updates"
    @activities = StudioActivity.for(@studio, visible_to: Current.user) if @tab == "activity"
    render :index
  end

  def update
    notification = public_find(Notification.for_member(@studio, Current.user), :id)
    return if performed?
    raise ActiveRecord::RecordNotFound unless notification.accessible?
    notification.update!(read_at: notification.read_at || Time.current)
    redirect_to notification.destination
  end

  def read_all
    inbox = Notification.for_member(@studio, Current.user)
    mentions = params[:scope] == "mentions"
    (mentions ? inbox.mentions : inbox.fyi).unread.update_all(read_at: Time.current)
    redirect_to (mentions ? mentions_studio_notifications_path(@studio) : studio_notifications_path(@studio)), notice: "All caught up.", status: :see_other
  end

  def preferences
    value = params[:email_notifications]
    return head :unprocessable_entity unless %w[0 1].include?(value)
    @studio.memberships.find_by!(user: Current.user).update!(email_notifications: value == "1")
    redirect_to studio_notifications_path(@studio), notice: "Email preference saved."
  end
end
