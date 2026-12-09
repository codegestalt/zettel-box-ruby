# frozen_string_literal: true

module ZettelBox
  module Resources
    class Subscribers < Base
      def create(email:, box_slug: nil)
        Validation.text!(email, :email, nonblank: true)
        response = @connection.post("#{box_path(box_slug)}/subscribers", { email: email })
        Protocol.validate(:subscriber_signup, response)
      end
    end
  end
end
