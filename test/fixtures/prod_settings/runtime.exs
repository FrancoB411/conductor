# Fixture for test/prod_settings_test.exs: a runtime.exs that needs three production settings.
import Config

if config_env() == :prod do
  config :fixture,
    database_url: System.fetch_env!("DATABASE_URL"),
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE"),
    api_key: System.fetch_env!("MISSING_NAME")
end
