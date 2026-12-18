require "test_helper"

# @covers PROJECT_WORK.structure
class SubtaskTest < ActiveSupport::TestCase
  setup do
    @project = Studio.create!(name: "Checklist studio").projects.create!(title: "Film")
    @task = @project.tasks.create!(title: "Opening")
  end

  test "validates checklist fields and deletes children with task" do
    item = @task.subtasks.build(title: "x" * 140)
    assert_predicate item, :valid?
    [ { title: " " }, { title: "x" * 141 }, { position: -1 }, { position: 1.5 }, { done: nil } ].each do |attrs|
      assert_not @task.subtasks.build({ title: "Check" }.merge(attrs)).valid?
    end
    item.save!
    @task.destroy!
    assert_not Subtask.exists?(item.id)
  end

  test "moves within task and summarizes every requested task in one query" do
    empty = @project.tasks.create!(title: "Credits")
    first = @task.subtasks.create!(title: "Sound", done: true)
    second = @task.subtasks.create!(title: "Color")
    second.move!(direction: "up")
    assert_equal [ second, first ], @task.subtasks.reload
    second.move!(direction: "up")
    assert_equal [ second, first ], @task.subtasks.reload
    assert_raises(ActiveRecord::RecordInvalid) { second.move!(direction: "left") }
    second.move!(direction: "down")
    assert_equal [ first, second ], @task.subtasks.reload
    assert_queries_count(1) do
      assert_equal({ @task.id => { total: 2, done: 1 }, empty.id => { total: 0, done: 0 } }, Task.subtask_summaries_for([ @task, empty ]))
    end
  end
end
