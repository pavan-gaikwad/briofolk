require "net/http"

module PmAgent::Http
  HTTP_OPEN_TIMEOUT = 10
  HTTP_READ_TIMEOUT = 45

  class Error < StandardError; end

  def post(path, content_type, body, &block)
    uri = URI("#{PmAgent.base_url.delete_suffix("/")}/#{path}")
    request = Net::HTTP::Post.new(uri)
    request["Authorization"] = "Bearer #{PmAgent.api_key}"
    request["Content-Type"] = content_type
    request.body = body
    @http_requester.call(uri, request) do |response|
      raise Error, "OpenAI request failed (HTTP #{response.code.to_i})" unless response.code.to_i.between?(200, 299)
      block.call(response)
    end
  end

  def request_http(uri, request, &block)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
      open_timeout: HTTP_OPEN_TIMEOUT, read_timeout: HTTP_READ_TIMEOUT) { |http| http.request(request, &block) }
  end
end
