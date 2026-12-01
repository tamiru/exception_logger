module ExceptionLogger
  module LoggedExceptionsHelper
    def pretty_exception_date(exception)
      if Date.today == exception.created_at.to_date
        if false # exception.created_at > Time.now - 4.hours
          "#{time_ago_in_words(exception.created_at).gsub(/about /,"~ ")} agox"
        else
          "Today, #{exception.created_at.strftime(Time::DATE_FORMATS[:exc_time])}"
        end
      else
        exception.created_at.strftime(Time::DATE_FORMATS[:exc_date])
      end
    end

    def filtered?
      [:query, :date_ranges_filter, :exception_names_filter, :controller_actions_filter].any? { |p| params[p] }
    end

    LIBRARY_FRAME = %r{/(gems|rubygems|bundler)/|/lib/ruby/\d|<internal:}

    # The backtrace as runs of application frames and library frames, so the view can show the
    # application's own lines and fold the framework lines between them.
    # [[:app, ["app/models/x.rb:3"]], [:library, ["…/gems/actionpack…", …]], …]
    def backtrace_groups(backtrace)
      backtrace.to_s.split("\n").reject(&:blank?).chunk_while do |a, b|
        a.match?(LIBRARY_FRAME) == b.match?(LIBRARY_FRAME)
      end.map { |lines| [lines.first.match?(LIBRARY_FRAME) ? :library : :app, lines] }
    end

    # A controller/action path that wraps after "::" and "/" instead of mid-word.
    def breakable_path(text)
      safe_join(text.to_s.split(%r{(?<=::|/)}), tag(:wbr))
    end

    # The stored request or environment text ("* URL: …\n* Format: …") as [label, value] pairs.
    def request_items(text)
      text.to_s.scan(/^\* ([^:]+):\s?(.*)$/).map { |label, value| [label.strip, value] }
    end

    def listify(text)
      list_items = text.scan(/^\s*\* (.+)/).map {|match| content_tag(:li, match.first) }
      content_tag(:ul, list_items)
    end

    def page_title(text)
      title = ""
      unless controller.application_name.blank?
        title << "#{controller.application_name} :: "
      end
      title << text.to_s
      content_for(:title, title.to_s)
    end

    # Rescue textilize call if RedCloth is not available.
    def pretty_format(text)
      begin
        textilize(text).html_safe
      rescue
        simple_format(text).html_safe
      end
    end
  end
end
