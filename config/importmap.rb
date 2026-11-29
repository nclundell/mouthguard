# Pin npm packages by running ./bin/importmap

pin "application"
pin "lexxy_bootstrap"
pin "lexxy", to: "lexxy.js"
pin "comment_image_preview", to: "comment_image_preview.js"
pin "comment_mentions", to: "comment_mentions.js"
pin "@rails/activestorage", to: "activestorage.esm.js"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
