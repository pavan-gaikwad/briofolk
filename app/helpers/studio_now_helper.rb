# @impl COLLABORATIVE_MENTIONS.identity
# @impl STUDIO_NOW.attention
module StudioNowHelper
  def now_item_path(item)
    case item
    when Engagement then studio_project_engagement_path(@studio, item.project, item)
    when MoneyEntry then studio_project_money_entry_path(@studio, item.project, item)
    when Deliverable
      item.status == "submitted" ? studio_project_submission_path(@studio, item.project, item) : work_detail_path(item)
    else work_detail_path(item)
    end
  end

  def work_detail_path(item)
    studio_project_edit_work_item_path(@studio, item.project, kind: item.model_name.plural, id: item.to_param)
  end

  # @impl PROJECT_WORK.home
  def home_work_link(item, list)
    return link_to(formatted_mention_body(item, "title", paragraph: false), now_item_path(item), class: "project-card-detail") unless item.is_a?(Task)

    link_to formatted_mention_body(item, "title", paragraph: false), studio_project_task_path(@studio, item.project, item, return_to: "home"), id: "#{list}-task-#{item.id}", class: "project-card-detail", data: { turbo_frame: "task_details", action: "click->task-panel#open" }
  end
end
