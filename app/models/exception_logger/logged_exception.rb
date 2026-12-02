module ExceptionLogger
  class LoggedException < ActiveRecord::Base
    self.table_name = "logged_exceptions"
    HOSTNAME = `hostname -s`.chomp
    # Only the CGI/HTTP variables (HTTP_*, REQUEST_*, SERVER_*, PATH_INFO, …) are stored. The
    # rack.* / action_dispatch.* / warden entries hold secrets and session data: Rails puts
    # action_dispatch.secret_key_base into every request env, plus rack.session, the cookie
    # jars and the parsed parameters.
    STORED_ENV_KEY = /\A[A-Z][A-Z0-9_]*\z/
    REDACTED_ENV_KEYS = %w[HTTP_COOKIE HTTP_AUTHORIZATION HTTP_X_CSRF_TOKEN RAW_POST_DATA].freeze

    class << self
      def create_from_exception(controller, exception, data)
        message = exception.message.inspect
        message << "\n* Extra Data\n\n#{data}" unless data.blank?
        e = create! \
          :exception_class => exception.class.name,
          :controller_name => controller.controller_path,
          :action_name     => controller.action_name,
          :message         => message,
          :backtrace       => exception.backtrace,
          :request         => controller.request
      end

      def host_name
        HOSTNAME
      end
    end

    scope :by_exception_class, lambda {|exception_class| where(:exception_class => exception_class)}
    scope :by_controller_and_action, lambda {|controller_name, action_name| where(:controller_name => controller_name, :action_name => action_name)}
    scope :by_controller, lambda {|controller_name| where(:controller_name => controller_name)}
    scope :by_action, lambda {|action_name| where(:action_name => action_name)}
    scope :message_like, lambda {|query|  where('message like ?', "%#{query}%")}
    scope :days_old, lambda {|day_number| where('created_at >= ?', day_number.to_f.days.ago.utc)}
    scope :sorted, lambda { order('created_at DESC') }
    # The list shows these only; backtrace, environment and request are large text columns
    # (tens of KB per row) that only the detail view needs.
    LIST_COLUMNS = %i[id exception_class controller_name action_name message created_at].freeze
    scope :for_list, lambda { select(*LIST_COLUMNS) }

    def name
      "#{self.exception_class} in #{self.controller_action}"
    end

    def backtrace=(trace)
      trace = sanitize_backtrace(trace) * "\n" unless trace.is_a?(String)
      write_attribute :backtrace, trace
    end

    def request=(request)
      if request.is_a?(String)
        write_attribute :request, request
      else
        # filtered_env / filtered_parameters also apply config.filter_parameters (substring and
        # nested match), so a header named like a filtered parameter is hidden too.
        request_env = request.filtered_env.select { |key, _| key.is_a?(String) && key.match?(STORED_ENV_KEY) }
        REDACTED_ENV_KEYS.each { |key| request_env[key] = '[FILTERED]' if request_env.key?(key) }
        max = request_env.keys.max { |a,b| a.length <=> b.length }
        env = request_env.keys.sort.inject [] do |env, key|
          env << '* ' + ("%-*s: %s" % [max.length, key, request_env[key].to_s.strip])
        end
        write_attribute(:environment, (env << "* Process: #{$$}" << "* Server : #{self.class.host_name}") * "\n")

        write_attribute(:request, [
            "* URL:#{" #{request.method.to_s.upcase}" unless request.get?} #{request.protocol}#{request.env["HTTP_HOST"]}#{request.fullpath}",
            "* Format: #{request.format.to_s}",
            "* Parameters: #{filtered_parameters(request).inspect}",
            "* Rails Root: #{rails_root}"
          ] * "\n")
      end
    end

    def controller_action
      @controller_action ||= "#{controller_name.camelcase}/#{action_name}"
    end

    def self.class_names
      select("DISTINCT exception_class").order(:exception_class).collect(&:exception_class)
    end

    def self.controller_actions
      select("DISTINCT controller_name, action_name").order(:controller_name,:action_name).collect(&:controller_action)
    end

    # { "NoMethodError" => 12, … } for the sidebar filter, by name
    def self.class_name_counts
      group(:exception_class).order(:exception_class).count
    end

    # { "Users/index" => 3, … } for the sidebar filter, by controller/action
    def self.controller_action_counts
      group(:controller_name, :action_name).order(:controller_name, :action_name).count
        .each_with_object({}) { |((controller, action), count), counts| counts["#{controller.to_s.camelcase}/#{action}"] = count }
    end

    # A frame from Ruby, a gem or Bundler rather than from the application (or its engines).
    LIBRARY_FRAME = %r{/(gems|rubygems|bundler)/|/lib/ruby/\d|<internal:}

    # The application's own backtrace lines, so the detail page shows where the code failed
    # without the hundreds of Rails and gem frames around it.
    def app_backtrace_lines
      backtrace_lines.reject { |line| line.match?(LIBRARY_FRAME) }
    end

    # How many framework lines the detail page leaves out, so it can say so.
    def hidden_frame_count
      backtrace_lines.size - app_backtrace_lines.size
    end

    # The stored backtrace, one frame per element.
    def backtrace_lines
      @backtrace_lines ||= backtrace.to_s.split("\n").reject(&:blank?)
    end

    private
    @@rails_root      = Pathname.new(Rails.root).cleanpath.to_s
    @@backtrace_regex = /^#{Regexp.escape(@@rails_root)}/

    def sanitize_backtrace(trace)
      trace.collect { |line| Pathname.new(line.gsub(@@backtrace_regex, "[RAILS_ROOT]")).cleanpath.to_s }
    end

    def rails_root
      @@rails_root
    end

    # Unparseable parameters (the BadRequest being logged, say) must not stop the log entry.
    def filtered_parameters(request)
      request.filtered_parameters
    rescue StandardError => e
      "[unreadable: #{e.class}]"
    end
  end
end
