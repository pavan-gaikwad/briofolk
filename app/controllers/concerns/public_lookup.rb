# @impl PUBLIC_IDS.resolve
module PublicLookup
  extend ActiveSupport::Concern

  private
    def public_find(relation, key)
      segment = params[key].to_s
      record = relation.klass.locate_public(relation, segment) || raise(ActiveRecord::RecordNotFound)
      yield record if block_given?
      path_key = request.path_parameters.key?(key.to_s) || request.path_parameters.key?(key.to_sym)
      return record unless path_key && (request.get? || request.head?) && segment != record.to_param
      redirect_to url_for(request.path_parameters.merge(key.to_sym => record.to_param).merge(request.query_parameters)), status: :found
      nil
    end
end
