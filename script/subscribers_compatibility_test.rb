# frozen_string_literal: true

# Opt-in Rails route compatibility, outside the gem's WebMock suite.
# Run from an isolated server checkout with this built gem selected in Bundler
# and ZETTEL_BOX_TEST_DATA pointing at a new disposable installation.
require "api/gem_test_case"
require "support/subscriber_setup"

class SubscribersGemCompatibilityTest < ActionDispatch::IntegrationTest
  include SubscriberSetup
  self.use_transactional_tests = false
  self.fixture_table_names = []

  setup do
    assert_equal "1.1.4", ZettelBox::VERSION
    setup_subscribers
    Net::HTTP.stubs(:new).with("localhost", 80, nil).returns(ApiGemTestCase::RackTransport.new(self))
    @issued = subscriber_credential
    @client = signup_client(@issued)
  end

  teardown { teardown_subscribers }

  test "public gem signup normalizes and preserves the original row on a deliberate repeat" do
    marker = @box.summary.fetch("content_updated_at")
    assert_equal accepted, @client.subscribers.create(email: "  Person@Example.TEST  ")
    original = subscriber_rows
    assert_equal 1, original.length
    assert_equal "person@example.test", original.first.fetch("email")
    travel 2.seconds do
      assert_equal accepted, @client.subscribers.create(email: "person@example.test", box_slug: @box.uid)
    end
    assert_equal original, subscriber_rows
    assert_equal marker, @box.summary.fetch("content_updated_at")
    Box::Runtime.shutdown!
    reopened = Box.open(uid: @box.uid, principal: @owner)
    assert_equal original.first.fetch("uid"), reopened.subscribers.fetch("rows").sole.fetch("uid")
  end

  test "signup scope denies content operations and another Box through the public gem" do
    other = subscriber_box("Other Box")
    [-> { @client.identity }, -> { @client.boxes.list }, -> { @client.boxes.find(slug: @box.uid) },
      -> { @client.zettels.list }, -> { @client.zettels.create(title: "Denied", operation_uid: SecureRandom.uuid) },
      -> { @client.subscribers.create(email: "person@example.test", box_slug: other.box_uid) }].each do |operation|
      error = assert_raises(ZettelBox::NotFoundError, &operation)
      assert_equal 404, error.status
      assert_equal "not_found", error.code
    end
    assert_equal 0, @box.subscribers.fetch("count")
  end

  test "server syntax validation and read only denial retain typed gem errors" do
    error = assert_raises(ZettelBox::BadRequestError) { @client.subscribers.create(email: "invalid-email") }
    assert_equal 400, error.status
    assert_equal "invalid_request", error.code
    reader = signup_client(subscriber_credential(purpose: "content", read_only: true))
    error = assert_raises(ZettelBox::NotFoundError) { reader.subscribers.create(email: "person@example.test") }
    assert_equal 404, error.status
    assert_equal "not_found", error.code
    assert_equal 0, @box.subscribers.fetch("count")
    writer = signup_client(subscriber_credential(purpose: "content"))
    assert_equal accepted, writer.subscribers.create(email: "person@example.test")
  end

  test "current ownership expiry and revocation are enforced on a retained gem client" do
    assert_equal accepted, @client.subscribers.create(email: "person@example.test")
    original = subscriber_rows
    replacement = subscriber_actor("Replacement owner")
    @registration.update!(owner_actor: replacement)
    error = assert_raises(ZettelBox::NotFoundError) { @client.subscribers.create(email: "other@example.test") }
    assert_equal 404, error.status
    @registration.update!(owner_actor: @owner)
    travel_to(@issued.credential.expires_at + 1.second) do
      error = assert_raises(ZettelBox::AuthenticationError) { @client.subscribers.create(email: "other@example.test") }
      assert_equal 401, error.status
      assert_equal "unauthorized", error.code
    end
    Node::Auth::ApiCredentials.revoke(session_id: @login.id, uid: @issued.credential.uid)
    error = assert_raises(ZettelBox::AuthenticationError) { @client.subscribers.create(email: "other@example.test") }
    assert_equal 401, error.status
    assert_equal "unauthorized", error.code
    assert_equal original, subscriber_rows
  end

  private

  def signup_client(issued)
    ZettelBox::Client.new(base_url: "http://localhost", token: issued.token, box_slug: @box.uid, retries: 0)
  end

  def accepted
    { "result" => { "accepted" => true } }
  end

  def subscriber_rows
    path = File.join(ZettelBox::RuntimeEnvironment.directory, "boxes", @box.uid, "content.sqlite3")
    database = SQLite3::Database.new(path, readonly: true, results_as_hash: true)
    database.execute("SELECT uid, email, created_at, updated_at FROM subscribers ORDER BY uid")
  ensure
    database&.close
  end
end
