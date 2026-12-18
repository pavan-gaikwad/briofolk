# @impl REPEAT_COLLABORATION.team
class MembershipsController < ApplicationController
  include StudioAccess

  def transfer
    member = public_find(@studio.memberships, :id)
    return if performed?
    @studio.with_lock do
      return head :forbidden unless studio_owner?
      @studio.transfer_ownership!(actor: Current.user, membership_id: member.id)
    end
    redirect_to edit_studio_path(@studio), notice: "Studio ownership updated."
  end

  def destroy
    member = public_find(@studio.memberships, :id)
    return if performed?
    @studio.with_lock do
      member.reload
      return head :forbidden unless studio_owner? || member.user_id == Current.user.id
      leaving = member.user_id == Current.user.id
      @studio.remove_member!(actor: Current.user, membership_id: member.id)
      redirect_to leaving ? studios_path : edit_studio_path(@studio), notice: "Membership ended. History is preserved; unfinished tasks are unassigned."
    end
  rescue ActiveRecord::RecordInvalid => error
    @team_error = error.record.errors.full_messages.to_sentence
    render "studios/edit", status: :unprocessable_entity
  end
end
