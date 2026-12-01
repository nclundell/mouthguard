class CommentMentionSubmission
  def initialize(comment, user_ids:, occurrences:)
    @comment = comment
    ids = Array(user_ids).first(50)
    positions = Array(occurrences).first(50)
    @selected_ids = []
    @occurrences = []
    ids.each_with_index do |id, index|
      selected_id = Integer(id, exception: false)
      occurrence = Integer(positions[index], exception: false) unless positions.empty?
      next unless selected_id && (positions.empty? || occurrence)

      @selected_ids << selected_id
      @occurrences << occurrence unless positions.empty?
    end
  end

  def prepare
    @original_body = @comment.body.body&.to_html
    @comment.mention_recovery = []
    return if @original_body.blank?

    users = User.where(id: @selected_ids).index_by(&:id)
    inferred = @occurrences.empty? ? selected_mention_occurrences(users) : nil
    @selected_ids.each_with_index.group_by { |id, _| users[id]&.mention_handle }.each do |handle, entries|
      next unless handle

      matches = @comment.body.to_plain_text.scan(mention_pattern(handle))
      used_occurrences = Set.new
      entries.each do |id, position|
        index = @occurrences.any? ? @occurrences[position] : inferred[position]
        next unless index && index >= 0 && index < matches.size && used_occurrences.add?(index)

        @comment.comment_mentions.build(user: users[id]) unless @comment.comment_mentions.any? { |mention| mention.user_id == id }
        @comment.mention_recovery << { id: id, handle: handle, name: users[id].mention_name, occurrence: index }
      end
    end
    replace_selected_mentions
  end

  def restore
    @comment.body = @original_body
  end

  private

  def mention_pattern(handle)
    /(?<![\w@])@#{Regexp.escape(handle)}(?![\w.+~'-])/i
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
    used_markers = Hash.new(0)
    @selected_ids.map do |id|
      user = users[id]
      next unless user

      handle = user.mention_handle
      pattern = mention_pattern(handle)
      matches = text.to_enum(:scan, pattern).map { Regexp.last_match }
      plain_matches = @comment.body.to_plain_text.scan(pattern)
      next unless matches.map(&:to_s) == plain_matches

      spans = markers[id.to_s] || []
      next if spans.any? && spans.size != @selected_ids.count(id)

      span = spans[used_markers[id]]
      if span
        used_markers[id] += 1
        node = span.children.first if span.children.size == 1
        next unless node&.text? && starts.key?(node) && node.text.casecmp?("@#{handle}")

        matches.index { |match| match.begin(0) == starts[node] && match.end(0) == starts[node] + node.text.length }
      elsif markers.empty? && matches.size == 1 &&
          @selected_ids.count { |selected_id| users[selected_id]&.mention_handle == handle } == 1
        0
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
