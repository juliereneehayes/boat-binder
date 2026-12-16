require_relative "boot"

require "rails/all"
require_relative "../lib/public_site"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module BoatBinder
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks public_site.rb heroku_forwarded_headers.rb])
    config.middleware.insert_before 0, PublicSite

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = "Pacific Time (US & Canada)"
    config.exceptions_app = ->(env) { ApplicationExceptions.call(env) }
    # Customer attachments are delivered only through Boat Binder controllers,
    # where the owning record and Account are authorized on every request.
    config.active_storage.draw_routes = false
    # Built-in analyzers and previewers read object contents before application
    # scan state is available. Boat Binder does not use their metadata or output.
    config.active_storage.analyzers = []
    config.active_storage.previewers = []
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
