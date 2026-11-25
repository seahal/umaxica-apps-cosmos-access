# frozen_string_literal: true

class OtpMailDeliveryJob < ActionMailer::MailDeliveryJob
  self.log_arguments = false

  around_enqueue do |job, enqueue|
    enqueue.call
    if job.enqueue_error
      job.enqueue_error = ActiveJob::EnqueueError.new("OTP mail queue unavailable")
    end
  rescue SolidQueue::Job::EnqueueError
    raise SolidQueue::Job::EnqueueError, "OTP mail queue unavailable", cause: nil
  end
end
