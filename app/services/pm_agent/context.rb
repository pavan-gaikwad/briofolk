# @impl PM_ASSISTANT.scope
class PmAgent::Context
  attr_reader :studio, :user, :membership, :thread, :focus, :modality

  def initialize(studio:, user:, thread:, membership: nil, focus: {}, modality: "text")
    @modality = modality == "voice" ? "voice" : "text"
    @studio, @user, @thread, @focus = studio, user, thread, focus.to_h.stringify_keys
    authorize!
    raise PmAgent::Errors::TerminalError if membership && membership != @membership
  end

  def authorize!
    raise PmAgent::Errors::TerminalError unless user.is_a?(User) && user.persisted?
    @membership = studio.memberships.find_by(user_id: user.id)
    raise PmAgent::Errors::TerminalError unless membership && thread.is_a?(PmAssistantThread) &&
      thread.persisted? && studio.pm_assistant_threads.exists?(id: thread.id, user_id: user.id)
  end

  def visible_projects = studio.projects.visible_to(user)

  def find_project!(id_or_public_id)
    Project.locate_public(visible_projects, id_or_public_id) || raise(PmAgent::Errors::TerminalError)
  end
end
