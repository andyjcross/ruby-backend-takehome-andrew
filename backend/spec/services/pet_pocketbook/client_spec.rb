require "rails_helper"

RSpec.describe PetPocketbook::Client do
  subject(:client) { described_class.new }

  let(:upstream_url) { PetPocketbook::Client::UPSTREAM_URL }
  let(:api_key) { PetPocketbook::Client::DEFAULT_API_KEY }

  describe "#fetch_schedule" do
    context "when the upstream returns a valid schedule" do
      let(:upstream_body) do
        {
          appointments: [
            { pet: { name: "Briar", type: "Hedgehog" }, time: "12:30 PM" },
            { pet: { name: "Nova",  type: "Cat" },      time: "9:00 AM" }
          ]
        }.to_json
      end

      before do
        stub_request(:get, upstream_url)
          .with(query: { api_key: api_key })
          .to_return(
            status: 200,
            body: upstream_body,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "sends api_key as a query param" do
        client.fetch_schedule
        expect(
          a_request(:get, upstream_url).with(query: { api_key: api_key })
        ).to have_been_made.once
      end

      it "returns an array of unpersisted Appointments" do
        result = client.fetch_schedule
        expect(result).to be_an(Array)
        expect(result.size).to eq(2)
        expect(result).to all(be_a(Appointment))
        expect(result).to all(be_new_record)
      end

      it "maps each upstream row onto an Appointment" do
        first, second = client.fetch_schedule

        expect(first).to have_attributes(
          pet_name: "Briar",
          pet_type: "Hedgehog",
          time: "12:30 PM"
        )
        expect(second).to have_attributes(
          pet_name: "Nova",
          pet_type: "Cat",
          time: "9:00 AM"
        )
      end

      it "assigns a unique UUID external_id to each Appointment" do
        ids = client.fetch_schedule.map(&:external_id)
        expect(ids).to all(match(UUID_PATTERN))
        expect(ids.uniq).to eq(ids)
      end
    end

    context "when the upstream returns a non-2xx status" do
      before do
        stub_request(:get, upstream_url)
          .with(query: { api_key: api_key })
          .to_return(status: 500, body: "boom")
      end

      it "raises UpstreamError with status 502 and the upstream status in the message" do
        expect { client.fetch_schedule }
          .to raise_error(PetPocketbook::Client::UpstreamError) do |error|
            expect(error.status).to eq(502)
            expect(error.message).to include("500")
          end
      end
    end

    context "when the upstream body is missing the appointments array" do
      before do
        stub_request(:get, upstream_url)
          .with(query: { api_key: api_key })
          .to_return(
            status: 200,
            body: { unexpected: "shape" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "raises UpstreamError referencing the missing array" do
        expect { client.fetch_schedule }
          .to raise_error(PetPocketbook::Client::UpstreamError, /appointments/)
      end
    end

    context "when the upstream body is not JSON" do
      before do
        stub_request(:get, upstream_url)
          .with(query: { api_key: api_key })
          .to_return(status: 200, body: "<html>oops</html>", headers: { "Content-Type" => "text/html" })
      end

      it "raises UpstreamError" do
        expect { client.fetch_schedule }
          .to raise_error(PetPocketbook::Client::UpstreamError)
      end
    end

    context "when the network fails" do
      before do
        stub_request(:get, upstream_url)
          .with(query: { api_key: api_key })
          .to_raise(Faraday::ConnectionFailed.new("connection refused"))
      end

      it "raises UpstreamError wrapping the transport failure" do
        expect { client.fetch_schedule }
          .to raise_error(PetPocketbook::Client::UpstreamError, /request failed.*connection refused/)
      end
    end
  end
end
