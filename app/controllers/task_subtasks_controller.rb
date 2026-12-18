# @impl PROJECT_WORK.structure
class TaskSubtasksController < ApplicationController
  include ProjectAccess
  before_action { @task = public_find(@project.tasks, :task_id) }

  def create
    mutate do
      @task.subtasks.create!(title: params.expect(subtask: [ :title ])[:title],
        position: (@task.subtasks.maximum(:position) || -1) + 1)
    end
  end

  def update
    mutate { item.update!(params.expect(subtask: %i[title done])) }
  end

  def move
    mutate { item.move!(direction: params[:direction]) }
  end

  def destroy
    mutate { item.destroy! }
  end

  private
    def item
      @task.subtasks.find(params[:id])
    end

    def mutate
      @project.with_lock do
        @task.reload
        raise ActiveRecord::RecordNotFound if @task.deleted_at?
        yield
        @project.touch
      end
      @saved_message = "Checklist saved."
      if turbo_frame_request?
        render "task_details/show", formats: [ :html ]
      else
        redirect_to studio_project_task_path(@studio, @project, @task, return_to: params[:return_to]), notice: @saved_message, status: :see_other
      end
    rescue ActiveRecord::RecordInvalid => error
      @error_message = error.message
      @invalid_item = error.record
      render "task_details/show", formats: [ :html ], status: :unprocessable_entity
    end
end
