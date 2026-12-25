class ApiConstants {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://fefreohwplsslphubodq.supabase.co',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_P-4jB3h-Q16odmu1XniDEw_QPvXgXtx',
  );

  /// Backward-compatible alias for the public client key (never a secret/service role key).
  static const String supabaseAnonKey = supabasePublishableKey;

  /// Enable once Google OAuth is configured in the Supabase dashboard.
  static const bool enableGoogleSignIn = bool.fromEnvironment(
    'ENABLE_GOOGLE_SIGN_IN',
    defaultValue: false,
  );

  /// Enable once Termii Sender ID / SMS provider secrets are live and
  /// `public.sms_otp_config.enabled` is set to true.
  static const bool enableSmsOtp = bool.fromEnvironment(
    'ENABLE_SMS_OTP',
    defaultValue: false,
  );

  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '448651380105-eue7obbkg7c6u4lepfus61g3c4r6fc6n.apps.googleusercontent.com',
  );

  static const String paystackPublicKey =
      'pk_live_132e32fb653261fe2c954cc8118178afb2d3cc53';
}
