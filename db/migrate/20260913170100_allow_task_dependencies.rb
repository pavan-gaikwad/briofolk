class AllowTaskDependencies < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :work_dependencies, "prerequisite_type IN ('Phase','Milestone','Deliverable') AND dependent_type IN ('Phase','Milestone','Deliverable')", name: "work_dependency_types"
    add_check_constraint :work_dependencies, "prerequisite_type IN ('Phase','Milestone','Deliverable','Task') AND dependent_type IN ('Phase','Milestone','Deliverable','Task')", name: "work_dependency_types"
  end
end
