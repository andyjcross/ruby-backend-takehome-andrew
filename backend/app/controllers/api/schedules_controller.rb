module Api
  class SchedulesController < ApplicationController
    DATE_PATTERN = /\A\d{4}-\d{2}-\d{2}\z/

    def show
      date = required_date_param
      return unless date

      schedule = Schedule.find_for_date(date)
      schedule ||= ScheduleSeeder.new(date: date).call

      render json: schedule_payload(schedule)
    rescue PetPocketbook::Client::UpstreamError => e
      render json: { error: e.message }, status: e.status
    end

    def update
      date = required_date_param
      return unless date

      appointments = appointments_from_params
      error_message = ScheduleAppointmentValidator.error_message(appointments)
      if error_message
        render json: { error: error_message }, status: :bad_request
        return
      end

      schedule = Schedule.find_or_initialize_by(date: Date.current)
      schedule.replace_appointments(appointments)
      render json: schedule_payload(schedule)
    end

    def destroy
      date = required_date_param
      return unless date

      schedule = Schedule.find_for_date(date)
      unless schedule
        render json: { error: "Schedule not found for date." }, status: :not_found
        return
      end

      schedule.remove_appointment!(params[:appointment_id])
      render json: schedule_payload(schedule)
    end

    private

    def required_date_param
      date = params[:date].to_s
      unless date.match?(DATE_PATTERN)
        render json: { error: "Missing or invalid `date` query param (expected YYYY-MM-DD)." }, status: :bad_request
        return nil
      end

      date
    end

    def appointments_from_params
      Array(params[:appointments]).map do |appointment|
        raw = appointment.respond_to?(:to_unsafe_h) ? appointment.to_unsafe_h : appointment
        raw = raw.deep_stringify_keys if raw.respond_to?(:deep_stringify_keys)
        raw
      end
    end

    def schedule_payload(schedule)
      {
        date: schedule.date.to_s,
        appointments: schedule.appointments.map(&:to_h)
      }
    end
  end
end
