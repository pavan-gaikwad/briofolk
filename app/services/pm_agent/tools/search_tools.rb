class PmAgent::Tools::SearchTools < PmAgent::Tools::Base
  describe "Discover deferred project management tools by keyword or name", { query: STRING }, %i[query]

  def call = { tools: PmAgent::ToolRegistry.search(args[:query]), mutated: false }
end
