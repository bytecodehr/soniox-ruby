# frozen_string_literal: true

class FakeTransport
  Request = Data.define(:method, :url, :options)

  attr_reader :requests

  def initialize
    @responses = []
    @requests = []
    @closed = false
  end

  def enqueue(status: 200, headers: {"content-type" => "application/json"}, body: "{}")
    @responses << Soniox::Transport::Response.new(status: status, headers: headers, body: body)
    self
  end

  def enqueue_json(payload, status: 200, headers: {})
    enqueue(status: status, headers: {"content-type" => "application/json"}.merge(headers), body: JSON.generate(payload))
  end

  def request(method, url, **options)
    @requests << Request.new(method.to_s.upcase, url, options)
    @responses.shift || raise("No fake response queued for #{method} #{url}")
  end

  def close
    @closed = true
  end

  def closed? = @closed
end
