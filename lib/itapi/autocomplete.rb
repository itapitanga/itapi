# frozen_string_literal: true

module Itapi
  # Displays an autocomplete popup (Gtk::Popover + Gtk::ListBox) below the
  # current cursor position. Triggered by Ctrl+Space.
  #
  # Usage:
  #   ac = Autocomplete.new(view)
  #   ac.show(items)   # items: array of { label:, kind:, insert_text: }
  #   ac.hide
  class Autocomplete
    MAX_ITEMS = 20

    def initialize(view)
      @view    = view
      @popover = nil
      @list    = nil
      @visible = false
    end

    def visible? = @visible

    # Show popup with given completion items.
    # items: array of hashes with keys :label, :kind (optional), :insert_text (optional)
    def show(items)
      return if items.nil? || items.empty?

      hide # Destroy any existing popover

      build_popover(items.first(MAX_ITEMS))
      position_popover

      @popover.show_all
      @visible = true
    rescue StandardError
      # If popup creation fails, just silently fail
      @visible = false
    end

    def hide
      begin
        @popover&.destroy
      rescue StandardError
        nil
      end
      @popover = nil
      @list    = nil
      @visible = false
    end

    private

    def build_popover(items)
      @popover = Gtk::Popover.new(@view)
      @popover.modal = false
      @popover.position = :bottom

      scroll = Gtk::ScrolledWindow.new
      scroll.set_policy(:never, :automatic)
      scroll.set_size_request(300, [items.length * 28, 200].min)

      @list = Gtk::ListBox.new
      @list.style_context.add_class("autocomplete-list")
      @list.selection_mode = :single

      items.each_with_index do |item, _i|
        row = build_row(item)
        @list.add(row)
      end

      @list.select_row(@list.get_row_at_index(0))

      @list.signal_connect("row-activated") do |_, row|
        apply_completion(row)
      end

      @popover.signal_connect("key-press-event") do |_, event|
        handle_key(event)
      end

      # Also handle keys from the view
      @view.signal_connect("key-press-event") do |_, event|
        handle_key(event) if @visible
      end

      scroll.add(@list)

      box = Gtk::Box.new(:vertical, 0)
      box.pack_start(scroll, expand: true, fill: true, padding: 0)
      @popover.add(box)
    end

    def build_row(item)
      row = Gtk::ListBoxRow.new
      row.style_context.add_class("autocomplete-row")
      row.instance_variable_set(:@completion_item, item)

      hbox = Gtk::Box.new(:horizontal, 6)
      hbox.margin_top    = 3
      hbox.margin_bottom = 3
      hbox.margin_start  = 8
      hbox.margin_end    = 8

      # Kind icon/label
      kind_lbl = Gtk::Label.new(kind_icon(item[:kind]))
      kind_lbl.style_context.add_class("autocomplete-kind")
      kind_lbl.set_size_request(20, -1)

      # Item label
      label = Gtk::Label.new(item[:label].to_s)
      label.xalign = 0.0
      label.expand = true

      hbox.pack_start(kind_lbl, expand: false, fill: false, padding: 0)
      hbox.pack_start(label,    expand: true,  fill: true,  padding: 0)
      row.add(hbox)
      row
    end

    def kind_icon(kind)
      # LSP CompletionItemKind numbers
      # rubocop:disable Lint/DuplicateBranch
      case kind
      when 2  then "⚙"   # Method
      when 3  then "fn"  # Function
      when 4  then "fn"  # Constructor
      when 5  then "■"   # Field
      when 6  then "■"   # Variable
      when 7  then "◆"   # Class
      when 9  then "◈"   # Module
      when 10 then "◻"   # Property
      when 14 then "\"\"" # Keyword
      else         "·"
      end
      # rubocop:enable Lint/DuplicateBranch
    end

    def position_popover
      buf  = @view.buffer
      iter = buf.get_iter_at(offset: buf.cursor_position)

      # Get cursor rect in buffer coords
      rect = @view.get_iter_location(iter)

      # Convert to window (widget) coords
      wx, wy = @view.buffer_to_window_coords(:widget, rect.x, rect.y + rect.height)

      gdk_rect = Gdk::Rectangle.new(wx, wy, 1, 1)
      @popover.set_pointing_to(gdk_rect)
    rescue StandardError
      # If positioning fails, popover will appear at default location
    end

    def handle_key(event)
      key = Gdk::Keyval.to_lower(event.keyval)
      case key
      when Gdk::Keyval::KEY_Escape
        hide
        true
      when Gdk::Keyval::KEY_Return, Gdk::Keyval::KEY_KP_Enter,
           Gdk::Keyval::KEY_Tab
        row = @list&.selected_row
        apply_completion(row) if row
        true
      when Gdk::Keyval::KEY_Down
        move_selection(:down)
        true
      when Gdk::Keyval::KEY_Up
        move_selection(:up)
        true
      end
    end

    def move_selection(dir)
      return unless @list

      rows    = @list.children.select(&:visible?)
      current = @list.selected_row
      idx     = current ? rows.index(current) : -1
      next_idx = dir == :down ? [idx + 1, rows.length - 1].min : [idx - 1, 0].max
      @list.select_row(rows[next_idx])
    end

    def apply_completion(row)
      item = row.instance_variable_get(:@completion_item)
      return unless item

      text = item[:insert_text] || item[:label]
      hide

      buf = @view.buffer
      buf.begin_user_action
      buf.insert_at_cursor(text.to_s)
      buf.end_user_action
    rescue StandardError
      # Don't crash on completion insertion failure
    end
  end
end
