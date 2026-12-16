class CommentMentionSubmission
  ALL_MENTION = Struct.new(:mention_handle, :mention_name).new("all", "@all")
  HERE_MENTION = Struct.new(:mention_handle, :mention_name).new("here", "@here")

  def initialize(comment, user_ids:, occurrences:)
    @comment = comment
    ids = Array(user_ids).first(1_000)
    positions = Array(occurrences).first(ids.size)
    @selected_ids = []
    @occurrences = []
    individual_count = 0
    special_count = 0
    ids.each_with_index do |id, index|
      selected_id = %w[all here].include?(id) ? id : Integer(id, exception: false)
      occurrence = Integer(positions[index], exception: false) unless positions.empty?
      next unless selected_id && (positions.empty? || occurrence)
      next if selected_id.is_a?(Integer) && individual_count >= 50
      next if selected_id.is_a?(String) && special_count >= 10

      @selected_ids << selected_id
      @occurrences << occurrence unless positions.empty?
      individual_count += 1 if selected_id.is_a?(Integer)
      special_count += 1 if selected_id.is_a?(String)
    end
  end

  def prepare
    @original_body = @comment.body.body&.to_html
    @comment.mention_recovery = []
    @recipient_ids = Set.new
    @mention_all = false
    @mention_here = false
    return if @original_body.blank?

    users = User.where(id: @selected_ids.grep(Integer)).index_by(&:id)
    users["all"] = ALL_MENTION
    users["here"] = HERE_MENTION
    inferred = selected_mention_occurrences(users)
    text, starts = text_positions(Nokogiri::HTML.fragment(@original_body))
    @selected_ids.each_with_index.group_by { |id, _| users[id]&.mention_handle }.each do |handle, entries|
      next unless handle

      matches = @comment.body.to_plain_text.scan(mention_pattern(handle))
      replaceable = text.to_enum(:scan, mention_pattern(handle)).map do
        match = Regexp.last_match
        starts.any? { |node, start| start <= match.begin(0) && match.end(0) <= start + node.text.length }
      end
      used_occurrences = Set.new
      entries.each do |id, position|
        index = @occurrences.any? ? @occurrences[position] : inferred[position]
        next unless index && index >= 0 && index < matches.size && replaceable[index]
        next if %w[all here].include?(id) &&
          (inferred[position] != index || !@valid_marked_occurrences.fetch(id, []).include?(index))
        next if @marked_ids.include?(id.to_s) && !@valid_marked_occurrences.fetch(id.to_s, []).include?(index)
        next unless used_occurrences.add?(index)

        if id == "all"
          @mention_all = true
        elsif id == "here"
          @mention_here = true
        else
          @recipient_ids.add(id)
        end
        @comment.mention_recovery << { id: id, handle: handle, name: users[id].mention_name, occurrence: index }
      end
    end
    @mention_all ||= literal_all_mention?
    replace_selected_mentions
    @comment.mention_recipient_ids = @recipient_ids.to_a
    @comment.mention_all = @mention_all
    @comment.mention_here = @mention_here
  end

  def restore
    @comment.body = @original_body
  end

  private

  def mention_pattern(handle)
    /(?<![\w@])@#{Regexp.escape(handle)}(?![\w@.+~'-])/i
  end

  def literal_all_mention?
    fragment = Nokogiri::HTML.fragment(@original_body)
    text, starts = text_positions(fragment)
    text.to_enum(:scan, mention_pattern("all")).any? do
      match = Regexp.last_match
      covered = starts.select { |node, start| start < match.end(0) && start + node.text.length > match.begin(0) }
      covered.any? && covered.none? { |node, _| excluded_mention_node?(node) } &&
        covered.none? do |node, start|
          span = node.parent
          marker_id = span["data-comment-mention-id"]
          span.name == "span" &&
            (marker_id == "all" || marker_id&.match?(/\A\d+\z/)) &&
            span.children.size == 1 && start == match.begin(0) &&
            start + node.text.length == match.end(0)
        end
    end
  end

  def excluded_mention_node?(node)
    node.ancestors.any? { |ancestor| %w[a code pre script style].include?(ancestor.name) }
  end

  def text_positions(fragment)
    text = +""
    starts = {}
    visit = lambda do |node|
      if node.text?
        starts[node] = text.length
        text << node.text
      elsif node.element? && !%w[script style].include?(node.name)
        text << "\n" if %w[p div li br].include?(node.name)
        node.children.each { |child| visit.call(child) }
      end
    end
    fragment.children.each { |node| visit.call(node) }
    [ text, starts ]
  end

  def selected_mention_occurrences(users)
    fragment = Nokogiri::HTML.fragment(@original_body)
    text, starts = text_positions(fragment)
    markers = fragment.css("span[data-comment-mention-id]").group_by { |span| span["data-comment-mention-id"] }
    @marked_ids = Set.new
    @valid_marked_occurrences = {}
    used_markers = Hash.new(0)
    @selected_ids.map do |id|
      user = users[id]
      next unless user

      handle = user.mention_handle
      pattern = mention_pattern(handle)
      matches = text.to_enum(:scan, pattern).map { Regexp.last_match }
      plain_matches = @comment.body.to_plain_text.scan(pattern)
      next unless matches.map(&:to_s) == plain_matches

      spans = (markers[id.to_s] || []).select { |span| span.text.match?(pattern) }
      @marked_ids.add(id.to_s) if spans.any?
      valid_spans = spans.filter_map do |candidate|
        child = candidate.children.first if candidate.children.size == 1
        next unless child&.text? && starts.key?(child) && child.text.casecmp?("@#{handle}")
        next if excluded_mention_node?(child)

        matches.index { |match| match.begin(0) == starts[child] && match.end(0) == starts[child] + child.text.length }
      end
      @valid_marked_occurrences[id.to_s] ||= valid_spans
      next if valid_spans.size > @selected_ids.count(id)

      if spans.any?
        index = valid_spans[used_markers[id]]
        used_markers[id] += 1
        index
      elsif !%w[all here].include?(id) && markers.empty? && matches.size == 1 &&
          @selected_ids.count { |selected_id| users[selected_id]&.mention_handle == handle } == 1
        match = matches.first
        0 if starts.any? { |node, start| start <= match.begin(0) && match.end(0) <= start + node.text.length }
      end
    end
  end

  def replace_selected_mentions
    fragment = Nokogiri::HTML.fragment(@original_body)
    fragment.css("[data-comment-mention-id]").each { |node| node.remove_attribute("data-comment-mention-id") }
    if @comment.mention_recovery.empty?
      @comment.body = fragment.to_html
      return
    end

    text, starts = text_positions(fragment)
    replacements = Hash.new { |hash, node| hash[node] = [] }
    @comment.mention_recovery.each do |entry|
      matches = text.to_enum(:scan, mention_pattern(entry[:handle])).map { Regexp.last_match }
      match = matches[entry[:occurrence]]
      next unless match

      node = starts.keys.find { |candidate| starts[candidate] <= match.begin(0) && match.end(0) <= starts[candidate] + candidate.text.length }
      replacements[node] << [ match.begin(0) - starts[node], match[0].length, entry[:name] ] if node
    end
    replacements.each do |node, entries|
      content = node.text
      cursor = 0
      entries.sort_by(&:first).each do |start, length, name|
        node.add_previous_sibling(Nokogiri::XML::Text.new(content[cursor...start], fragment)) if start > cursor
        strong = Nokogiri::XML::Node.new("strong", fragment)
        strong["class"] = "font-semibold"
        strong.content = name
        node.add_previous_sibling(strong)
        cursor = start + length
      end
      node.content = content[cursor..]
    end
    @comment.body = fragment.to_html
  end
end
