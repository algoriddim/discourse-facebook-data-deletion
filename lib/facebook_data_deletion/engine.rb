# frozen_string_literal: true

module ::FacebookDataDeletion
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace FacebookDataDeletion
    config.autoload_paths << File.join(config.root, "lib")
  end
end
