# @impl PROJECT_WORK.structure
module StudioTaskWorkspace
  private
    def load_studio_tasks(home: false)
      @projects = @studio.projects.visible_to(Current.user)
      tasks = Task.where(project_id: @projects.select(:id)).includes(:project, :phase, :assignee).to_a
      mine_ids = @studio.people.where(user_id: Current.user.id).pluck(:id)
      open_tasks = tasks.reject { |task| Task::CLOSED_STATUSES.include?(task.status) }
      review_ids = WorkDependency.active.where(dependent_type: "Task", prerequisite_type: "Deliverable",
        prerequisite_id: Deliverable.where(project_id: @projects.select(:id), status: "submitted").select(:id)).pluck(:dependent_id)
      @task_groups = {
        "mine" => open_tasks.select { |task| mine_ids.include?(task.assignee_id) },
        "assigned" => open_tasks.select { |task| (task.assigned_by_id == Current.user.id || (task.assigned_by_id.nil? && task.created_by_id == Current.user.id)) && task.assignee_id.present? && !mine_ids.include?(task.assignee_id) },
        "open" => open_tasks,
        "reviews" => open_tasks.select { |task| review_ids.include?(task.id) },
        "overdue" => open_tasks.select { |task| task.target_on && task.target_on < @studio.today },
        "all" => tasks,
        "completed" => tasks.select { |task| Task::CLOSED_STATUSES.include?(task.status) }
      }
      allowed = %w[mine assigned open reviews overdue all completed]
      @tasks_view = allowed.include?(params[:tasks_view]) ? params[:tasks_view] : (@task_groups["mine"].any? ? "mine" : "open")
      @studio_tasks = @task_groups.fetch(@tasks_view)
      @studio_tasks = @studio_tasks.select { |task| task.project.to_param == params[:project_filter] } if params[:project_filter].present?
      @studio_tasks.sort_by! { |task| [ Task::CLOSED_STATUSES.include?(task.status) ? 1 : 0, task.target_on || Date.new(9999), task.status == "in_progress" ? 0 : 1, task.project.title, task.position, task.id ] }
      @task_comment_summaries = Task.comment_summaries_for(@studio_tasks, Current.user)
      @preferences = ProjectPreference.where(user: Current.user, project_id: @projects.select(:id)).index_by(&:project_id)
      @recent_projects = @projects.sort_by { |project| [ -(@preferences[project.id]&.last_accessed_at&.to_f || 0), -project.updated_at.to_f, project.title ] }
      @composer_project = @recent_projects.first
      @selected_project = @recent_projects.find { |project| project.to_param == params[:project_filter] }
      @project_task_counts = {}
      visible = @projects.to_a
      visible.each do |project|
        ids = [ project.id ]
        loop do
          children = visible.select { |child| ids.include?(child.parent_id) }.map(&:id) - ids
          break if children.empty?
          ids.concat(children)
        end
        @project_task_counts[project.id] = [ @task_groups["mine"].count { |task| ids.include?(task.project_id) }, open_tasks.count { |task| ids.include?(task.project_id) } ]
      end
    end
end
