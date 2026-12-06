# frozen_string_literal: true

require_relative "test_helper"

class AttachmentsTest < ApiTest
  def upload_inputs(io = StringIO.new("\x00\xffbinary\n".b))
    { slug: SLUG, io: io, filename: 'résumé "draft".pdf', sha256: Digest::SHA256.hexdigest("\x00\xffbinary\n".b), operation_uid: OPERATION }
  end

  def stub_upload(status: 200, response: { path: "attachments/#{UUID}/file.pdf", content_type: "application/pdf" })
    stub_request(:post, "#{ORIGIN}/api/v1#{Z}/attachments")
      .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/json", "Content-Type" => %r{\Amultipart/form-data; boundary=.+} }) do |request|
        boundary = request.headers.fetch("Content-Type").split("boundary=").last.delete('"')
        parts = request.body.b.split("--#{boundary}".b)
        file = parts.find { |part| part.include?('name="file"'.b) }
        fields_ok = %w[sha256 operation_uid].all? do |key|
          part = parts.find { |item| item.include?("name=\"#{key}\"".b) }
          part && part.split("\r\n\r\n", 2).last == "#{upload_inputs.fetch(key.to_sym)}\r\n"
        end
        file && file.include?('filename="résumé \"draft\".pdf"'.b) &&
          file.split("\r\n\r\n", 2).last == "\x00\xffbinary\n\r\n".b && fields_ok
      end
      .to_return(status: status, body: JSON.generate(response), headers: { "Content-Type" => "application/json" })
  end

  def test_real_multipart_keeps_bytes_utf8_filename_checksum_and_io_ownership
    io = StringIO.new("\x00\xffbinary\n".b)
    request = stub_upload
    result = @client.attachments.upload(**upload_inputs(io))
    assert_equal({ "path" => "attachments/#{UUID}/file.pdf", "content_type" => "application/pdf" }, result)
    refute io.closed?
    assert_requested request, times: 1
    assert_not_requested :post, "#{ORIGIN}/api/v1#{Z}"
  end

  def test_upload_error_mapping_and_io_ownership_on_failure
    [[413, "too_large", ZettelBox::PayloadTooLargeError], [422, "integrity", ZettelBox::ValidationError]].each do |status, code, klass|
      request = stub_upload(status: status, response: { error: { code: code, message: "File verification failed." } })
      io = upload_inputs.fetch(:io)
      error = assert_raises(klass) { @client.attachments.upload(**upload_inputs(io)) }
      assert_equal status, error.status
      assert_equal code, error.code
      refute io.closed?
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_binary_and_zero_byte_downloads_are_not_json_parsed
    ["\x00\xff\x80binary\n".b, "".b, '{"valid": "json bytes"}'.b].each do |bytes|
      request = stub_request(:get, "#{ORIGIN}/api/v1#{Z}/attachments/#{UUID}")
        .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/octet-stream" })
        .to_return(body: bytes, headers: { "Content-Type" => "application/octet-stream", "Content-Disposition" => 'attachment; filename="file.pdf"' })
      result = @client.attachments.download(slug: SLUG, attachment_uid: UUID)
      assert_equal bytes, result
      assert_equal Encoding::BINARY, result.encoding
      assert_requested request
      WebMock.reset!
    end
  end

  def test_download_errors_use_the_normal_http_decoder
    stub_request(:get, "#{ORIGIN}/api/v1#{Z}/attachments/#{UUID}")
      .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/octet-stream" })
      .to_return(status: 404, body: JSON.generate(error: { code: "not_found", message: "Resource not found." }))
    error = assert_raises(ZettelBox::NotFoundError) { @client.attachments.download(slug: SLUG, attachment_uid: UUID) }
    assert_equal "not_found", error.code
  end

  def test_upload_rejects_header_injection_unsafe_names_and_bad_integrity_identities
    ["evil\r\nInjected: header", "evil\0.pdf", "../file", "a/b", "a\\b", ".", "..", "", "x" * 256, "\xff".dup.force_encoding("UTF-8")].each do |name|
      assert_raises(ArgumentError) { @client.attachments.upload(**upload_inputs.merge(filename: name)) }
    end
    ["UPPER#{'A' * 59}", "short", nil].each do |checksum|
      assert_raises(ArgumentError) { @client.attachments.upload(**upload_inputs.merge(sha256: checksum)) }
    end
    assert_raises(ArgumentError) { @client.attachments.upload(**upload_inputs.merge(operation_uid: "not-uuid")) }
    assert_raises(ArgumentError) { @client.attachments.upload(**upload_inputs.merge(io: "not-io")) }
    assert_raises(ArgumentError) { @client.attachments.download(slug: SLUG, attachment_uid: "../elsewhere") }
    assert_not_requested :any, /.*/
  end

  def test_upload_is_never_retried_even_with_get_retries_enabled
    target = client(retries: 3)
    request = stub_upload(status: 503, response: { error: { code: "unavailable", message: "Unavailable." } })
    assert_raises(ZettelBox::ServerError) { target.attachments.upload(**upload_inputs) }
    assert_requested request, times: 1
  end

  def test_upload_requires_the_bare_envelope
    stub_upload(response: { result: { path: "attachments/#{UUID}/file.pdf", content_type: "application/pdf" } })
    assert_raises(ZettelBox::ProtocolError) { @client.attachments.upload(**upload_inputs) }
  end
end
