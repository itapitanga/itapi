# frozen_string_literal: true

require "open3"
require "json"
require "uri"

module Itapi
  # JSON-RPC 2.0 Language Server Protocol client.
  # Manages one LSP server process per language.
  # All callbacks are dispatched back to the GTK main loop via GLib::Idle.add.
  # rubocop:disable Metrics/ClassLength
  class LspClient
    # Map of language name (lowercase) to server command
    SERVERS = {
      "ruby" => %w[ruby-lsp],
      "python" => %w[pylsp],
      "c" => %w[clangd],
      "c++" => %w[clangd],
      "javascript" => %w[typescript-language-server --stdio],
      "typescript" => %w[typescript-language-server --stdio],
      "go" => %w[gopls],
      "rust" => %w[rust-analyzer]
    }.freeze

    attr_reader :language

    def initialize(language, &on_notification)
      @language        = language
      @on_notification = on_notification
      @stdin           = nil
      @stdout          = nil
      @stderr          = nil
      @thread          = nil
      @msg_id          = 0
      @pending         = {} # id => callback
      @started         = false
      @initialized     = false
      @root_uri        = nil
    end

    def start(root_path)
      cmd = SERVERS[language&.downcase]
      return false unless cmd
      return false unless executable_available?(cmd.first)

      @root_uri = path_to_uri(root_path)

      begin
        @stdin, @stdout, @stderr, _wait = Open3.popen3(*cmd)
      rescue StandardError
        return false
      end

      @started = true
      start_reader_thread

      send_initialize(root_path)
      true
    rescue StandardError
      @started = false
      false
    end

    def stop
      return unless @started

      send_notification("exit", {})
      begin
        @stdin&.close
      rescue StandardError
        nil
      end
      begin
        @stdout&.close
      rescue StandardError
        nil
      end
      begin
        @stderr&.close
      rescue StandardError
        nil
      end
      begin
        @thread&.kill
      rescue StandardError
        nil
      end
      @started      = false
      @initialized  = false
    end

    def started? = @started
    def initialized? = @initialized

    # Notify server that a file was opened
    def did_open(path, text, language_id: nil)
      return unless @initialized

      lang = language_id || language_id_for(path)
      send_notification("textDocument/didOpen", {
                          textDocument: {
                            uri: path_to_uri(path),
                            languageId: lang,
                            version: 1,
                            text: text
                          }
                        })
    end

    # Notify server that a file changed
    def did_change(path, text, version: 2)
      return unless @initialized

      send_notification("textDocument/didChange", {
                          textDocument: {
                            uri: path_to_uri(path),
                            version: version
                          },
                          contentChanges: [{ text: text }]
                        })
    end

    # Notify server that a file was saved
    def did_save(path)
      return unless @initialized

      send_notification("textDocument/didSave", {
                          textDocument: { uri: path_to_uri(path) }
                        })
    end

    # Request completions. Calls block with array of completion items.
    def completion(path, line, character, &callback)
      return unless @initialized

      send_request("textDocument/completion", {
                     textDocument: { uri: path_to_uri(path) },
                     position: { line: line, character: character }
                   }, &callback)
    end

    # Go to definition. Calls block with [{ uri:, line:, character: }] or nil.
    def definition(path, line, character, &callback)
      return unless @initialized

      send_request("textDocument/definition", {
                     textDocument: { uri: path_to_uri(path) },
                     position: { line: line, character: character }
                   }) do |result|
        locations = normalize_locations(result)
        callback.call(locations)
      end
    end

    # Find all references. Calls block with [{ uri:, line:, character: }].
    def references(path, line, character, &callback)
      return unless @initialized

      send_request("textDocument/references", {
                     textDocument: { uri: path_to_uri(path) },
                     position: { line: line, character: character },
                     context: { includeDeclaration: true }
                   }) do |result|
        locations = normalize_locations(result)
        callback.call(locations)
      end
    end

    # Hover documentation. Calls block with markdown/plaintext string or nil.
    def hover(path, line, character, &callback)
      return unless @initialized

      send_request("textDocument/hover", {
                     textDocument: { uri: path_to_uri(path) },
                     position: { line: line, character: character }
                   }) do |result|
        text = extract_hover_text(result)
        callback.call(text)
      end
    end

    private

    # ── Reader thread ──────────────────────────────────────────────────────────

    def start_reader_thread
      @thread = Thread.new do
        loop do
          msg = read_message
          break if msg.nil?

          dispatch_message(msg)
        end
      rescue StandardError
        # Thread exits silently on server crash
      end
      @thread.abort_on_exception = false
    end

    def read_message
      headers = {}
      loop do
        line = @stdout.gets
        return nil if line.nil?

        line = line.strip
        break if line.empty?

        k, v = line.split(":", 2)
        headers[k.strip] = v.strip if k && v
      end

      length = headers["Content-Length"]&.to_i
      return nil unless length&.positive?

      body = @stdout.read(length)
      return nil if body.nil?

      JSON.parse(body, symbolize_names: false)
    rescue JSON::ParserError, Errno::EPIPE, IOError
      nil
    end

    def dispatch_message(msg)
      if msg["id"] && @pending[msg["id"]]
        # Response to a request we sent
        cb = @pending.delete(msg["id"])
        result = msg["result"]
        GLib::Idle.add do
          cb.call(result)
          false
        end
      elsif msg["method"]
        # Server-initiated notification or request
        handle_server_notification(msg)
      end
    end

    def handle_server_notification(msg)
      method = msg["method"]
      params = msg["params"]

      case method
      when "initialized"
        # Server sent initialized (rare — usually we get nothing back)
      when "textDocument/publishDiagnostics"
        GLib::Idle.add do
          @on_notification&.call(:diagnostics, params)
          false
        end
      else
        # Forward other notifications to caller
        GLib::Idle.add do
          @on_notification&.call(method.to_sym, params)
          false
        end
      end
    end

    # ── Wire protocol ──────────────────────────────────────────────────────────

    def send_request(method, params, &callback)
      id = next_id
      @pending[id] = callback if callback
      write_message({
                      jsonrpc: "2.0",
                      id: id,
                      method: method,
                      params: params
                    })
      id
    end

    def send_notification(method, params)
      write_message({
                      jsonrpc: "2.0",
                      method: method,
                      params: params
                    })
    end

    def write_message(hash)
      body = JSON.generate(hash)
      header = "Content-Length: #{body.bytesize}\r\n\r\n"
      @stdin.write(header + body)
      @stdin.flush
    rescue Errno::EPIPE, IOError
      # Server crashed
      @started = false
    end

    def next_id
      @msg_id += 1
    end

    # ── Initialization handshake ───────────────────────────────────────────────

    def send_initialize(root_path)
      send_request("initialize", {
                     processId: Process.pid,
                     rootUri: @root_uri,
                     rootPath: root_path,
                     capabilities: {
                       textDocument: {
                         synchronization: { dynamicRegistration: false },
                         completion: { dynamicRegistration: false },
                         publishDiagnostics: {}
                       }
                     },
                     initializationOptions: {}
                   }) do |_result|
        send_notification("initialized", {})
        @initialized = true
      end
    end

    # ── Helpers ────────────────────────────────────────────────────────────────

    def path_to_uri(path)
      "file://#{File.expand_path(path)}"
    end

    def language_id_for(path)
      ext = File.extname(path).downcase
      {
        ".rb" => "ruby", ".py" => "python",
        ".js" => "javascript", ".ts" => "typescript",
        ".jsx" => "javascriptreact", ".tsx" => "typescriptreact",
        ".c" => "c", ".cpp" => "cpp", ".h" => "c",
        ".go" => "go", ".rs" => "rust",
        ".java" => "java", ".sh" => "shellscript"
      }.fetch(ext, "plaintext")
    end

    def executable_available?(cmd)
      system("which #{cmd} > /dev/null 2>&1")
    end

    # Normalize LSP Location | LocationLink | array thereof into
    # [{ uri:, line:, character: }]
    def normalize_locations(result)
      locs = if result.is_a?(Array)
               result
             else
               (result ? [result] : [])
             end
      locs.filter_map do |loc|
        uri   = loc["uri"] || loc["targetUri"]
        range = loc["range"] || loc["targetSelectionRange"] || loc["targetRange"]
        next unless uri && range

        { uri: uri, line: range.dig("start", "line").to_i,
          character: range.dig("start", "character").to_i }
      end
    end

    def extract_hover_text(result)
      return nil unless result

      content = result["contents"]
      case content
      when String then content
      when Hash   then content["value"] || content["language"] || content.to_s
      when Array
        content.map { |c| c.is_a?(Hash) ? c["value"] : c.to_s }.join("\n")
      end
    end
  end
  # rubocop:enable Metrics/ClassLength

  # ── LspManager: one client per language, shared across tabs ─────────────────

  # Maintains a pool of LspClient instances, one per language, shared across all tabs.
  class LspManager
    def initialize
      @clients = {}
    end

    def client_for(language, root_path, &on_notification)
      return nil unless language

      key = language.downcase
      unless @clients[key]&.started?
        client = LspClient.new(key, &on_notification)
        return nil unless client.start(root_path || Dir.pwd)

        @clients[key] = client

      end
      @clients[key]
    end

    def stop_all
      @clients.each_value(&:stop)
      @clients.clear
    end
  end
end
