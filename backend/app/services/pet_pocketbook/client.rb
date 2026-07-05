module PetPocketbook
  class Client
    UPSTREAM_URL = "https://candidate.petpocketbook.com/schedule".freeze
    DEFAULT_API_KEY = "jQkI63suJhqd3DtL".freeze

    UpstreamError = Class.new(StandardError) do
      attr_reader :status

      def initialize(message, status: 502)
        super(message)
        @status = status
      end
    end

    def fetch_schedule
      response = connection.get(UPSTREAM_URL, api_key: api_key)

      unless response.success?
        raise UpstreamError.new(
          "PetPocketbook upstream returned HTTP #{response.status}"
        )
      end

      body = response.body
      rows = body.is_a?(Hash) ? body["appointments"] : nil

      unless rows.is_a?(Array)
        raise UpstreamError.new(
          "PetPocketbook upstream response did not include an `appointments` array"
        )
      end

      rows.map { |row| Appointment.from_upstream(row) }
    rescue Faraday::Error => e
      raise UpstreamError.new(
        "PetPocketbook upstream request failed: #{e.message}"
      )
    end

    private

    def api_key
      ENV.fetch("PETPOCKETBOOK_API_KEY", DEFAULT_API_KEY)
    end

    def connection
      @connection ||= Faraday.new do |f|
        f.response :json, content_type: /\bjson$/
        f.adapter Faraday.default_adapter
      end
    end
  end
end
