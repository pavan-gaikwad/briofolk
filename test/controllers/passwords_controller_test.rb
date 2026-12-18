require "test_helper"

# @covers STUDIO_FOUNDATION.sessions
class PasswordsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:one) }

  test "recovery sends only for known email with identical feedback" do
    get new_password_path
    assert_response :success
    assert_emails(1) { post password_path, params: { email_address: @user.email_address } }
    message = flash[:notice]
    assert_emails(0) { post password_path, params: { email_address: "unknown@example.test" } }
    assert_equal message, flash[:notice]
    assert_redirected_to new_session_path
  end

  test "reset expires and invalid links redirect" do
    token = @user.password_reset_token
    get edit_password_path(token: token)
    assert_response :success
    travel 20.minutes do
      get edit_password_path(token: token)
      assert_redirected_to new_password_path
    end
    get edit_password_path(token: "invalid")
    assert_redirected_to new_password_path
  end

  test "valid reset invalidates sessions and old reset token" do
    sign_in_as @user
    token = @user.password_reset_token
    patch password_path, params: { token: token, password: "a different password", password_confirmation: "a different password" }
    assert_redirected_to new_session_path
    assert_empty @user.sessions.reload
    assert @user.reload.authenticate("a different password")
    get edit_password_path(token: token)
    assert_redirected_to new_password_path
  end

  test "invalid or blank password retains credentials" do
    token = @user.password_reset_token
    [ [ "short", "short" ], [ "long enough password", "mismatch" ], [ "", "" ] ].each do |password, confirmation|
      assert_no_changes -> { @user.reload.password_digest } do
        patch password_path, params: { token: token, password: password, password_confirmation: confirmation }
        assert_response :unprocessable_entity
        assert_select "[role=alert]"
      end
    end
  end
end
