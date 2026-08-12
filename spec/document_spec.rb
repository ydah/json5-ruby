# frozen_string_literal: true

RSpec.describe JSON5::Document do
  def lexer_tokens(source, preserve_trivia: false)
    input = JSON5::Input.new(source, limits: JSON5::Limits.unbounded)
    lexer = JSON5::Lexer.new(input, limits: JSON5::Limits.unbounded, preserve_trivia: preserve_trivia)
    tokens = []
    loop do
      token = lexer.next_token
      tokens << token
      break if token.kind == :EOF
    end
    tokens
  end

  def scalar_raws(node)
    case node
    when JSON5::ArrayNode
      node.elements.flat_map { |element| scalar_raws(element) }
    when JSON5::ObjectNode
      node.members.flat_map { |member| scalar_raws(member.value) }
    else
      [node.raw]
    end
  end

  def exposed_trivia(document)
    trivia = document.trailing_trivia.dup
    visit = lambda do |node|
      trivia.concat(node.leading_trivia, node.trailing_trivia)
      case node
      when JSON5::ArrayNode
        node.element_trailing_trivia.each { |items| trivia.concat(items) }
        node.elements.each { |element| visit.call(element) }
      when JSON5::ObjectNode
        node.members.each { |member| visit.call(member) }
      when JSON5::MemberNode
        trivia.concat(node.colon_leading_trivia)
        visit.call(node.name)
        visit.call(node.value)
      end
    end
    visit.call(document.root)
    trivia
  end

  def trivia_signature(trivia)
    [trivia.kind, trivia.start_byte, trivia.end_byte, trivia.raw]
  end

  it "keeps source spans, raw lexemes, and trivia" do
    source = " /* leading */ {a: 0x2a, b: 'x',} // trailing\n"
    document = JSON5.parse_document(source)
    expect(document.source).to eq(source)
    expect(document.root.type).to eq(:object)
    expect(document.root.raw).to eq("{a: 0x2a, b: 'x',}")
    expect(document.root.members.map { |member| member.name.type }).to eq(%i[identifier_name identifier_name])
    expect(document.root.members.first.value.raw).to eq("0x2a")
    expect(document.root.members.first.value.raw_span).to eq(JSON5::ByteSpan.new(19, 23))
    expect(document.root.members.first.name.raw_span).to eq(JSON5::ByteSpan.new(16, 17))
    expect(document.root.members.last.value.quote).to eq(0x27)
    expect(document.root.members.first.name.leading_trivia).to be_empty
    expect(document.trailing_trivia.map(&:kind)).to include(:line_comment)
  end

  it "owns its source by default" do
    source = String.new("{a: 1}")
    document = JSON5.parse_document(source)
    source.replace("{b: 2}")
    expect(document.raw).to eq("{a: 1}")
  end

  it "retains duplicate members" do
    document = JSON5.parse_document("{a: 1, a: 2}")
    expect(document.root.members.map { |member| member.value.raw }).to eq(%w[1 2])
  end

  it "uses the generated grammar without recursive-descent stack growth" do
    source = "[" * 5_000 + "0" + "]" * 5_000
    document = JSON5.parse_document(source, limits: JSON5::Limits.unbounded, preserve_trivia: false)

    node = document.root
    5_000.times { node = node.elements.fetch(0) }
    expect(node.raw).to eq("0")
  end

  it "exposes the documented identifier and number schema" do
    document = JSON5.parse_document("{abc: 1, n: 1.0, h: 0x1, i: Infinity, z: NaN}")
    members = document.root.members

    expect(members.first.name.decoded_code_units).to eq(members.first.name.code_units)
    expect(members.map { |member| member.value.classification })
      .to eq(%i[decimal decimal hex infinity nan])
  end

  it "reports the same generated-grammar error vocabulary as value mode" do
    ["{a:}", "[1,,2]", "1 2"].each do |source|
      value_error = begin
        JSON5.parse(source)
      rescue JSON5::ParseError => error
        error
      end
      document_error = begin
        JSON5.parse_document(source)
      rescue JSON5::ParseError => error
        error
      end

      expect([document_error.code, document_error.unexpected, document_error.expected])
        .to eq([value_error.code, value_error.unexpected, value_error.expected]), source
    end
  end

  it "retains trivia around member punctuation and container closings" do
    source = "{a /* before-colon */ : 1 /* after-value */, /* before-member */ b: 2, /* before-close */} /* trailing */"
    document = JSON5.parse_document(source)
    first, second = document.root.members

    expect(first.colon_leading_trivia.map(&:kind)).to include(:block_comment)
    expect(first.colon_leading_trivia.map(&:raw).join).to include("before-colon")
    expect(first.colon_span).to eq(JSON5::ByteSpan.new(22, 23))
    expect(first.colon_span).to be_frozen
    expect(first.trailing_trivia.map(&:raw).join).to include("after-value")
    expect(second.name.leading_trivia.map(&:raw).join).to include("before-member")
    expect(document.root.trailing_trivia.map(&:raw).join).to include("before-close")
    expect(document.trailing_trivia.map(&:raw).join).to include("trailing")
    expect(document.root.trailing_trivia.first.raw).to be_frozen
  end

  it "retains trivia between array elements and before a closing bracket" do
    array = JSON5.parse_document("[1 /* after-value */, /* before-close */]").root

    expect(array.element_trailing_trivia.length).to eq(1)
    expect(array.element_trailing_trivia.first.map(&:raw).join).to include("after-value")
    expect(array.trailing_trivia.map(&:raw).join).to include("before-close")
  end

  it "keeps distinct scalar nodes in multi-element and nested arrays" do
    document = JSON5.parse_document('[1,true,"x",[2,false]]')

    expect(document.root.elements.first(3).map(&:raw)).to eq(["1", "true", '"x"'])
    expect(document.root.elements.last).to be_a(JSON5::ArrayNode)
    expect(document.root.elements.last.elements.map(&:raw)).to eq(["2", "false"])
  end

  it "matches lexer scalar lexemes across generated nested arrays" do
    random = Random.new(12_345)
    lexemes = ["null", "true", "false", "0", "-2.5e+3", "0x2a", ".5", "NaN", "+Infinity", "'x'", '"a\\n"']
    build_array = nil
    build_array = lambda do |depth|
      values = Array.new(random.rand(2..5)) do
        if depth < 3 && random.rand(4).zero?
          build_array.call(depth + 1)
        else
          lexemes.fetch(random.rand(lexemes.length))
        end
      end
      "[#{values.join(',')}]"
    end

    50.times do
      source = build_array.call(0)
      token_raws = lexer_tokens(source).filter_map do |token|
        token.raw if %i[STRING NUMBER INFINITY NAN TRUE FALSE NULL].include?(token.kind)
      end
      expect(scalar_raws(JSON5.parse_document(source).root)).to eq(token_raws), source
    end
  end

  it "exposes every lexer trivia span through a nested Document graph" do
    source = " /* root */ [ /* first */ { /* name */ a /* colon */ : /* value */ " \
      "[1 /* comma */, /* second */ true /* inner-close */] /* member-comma */, " \
      "/* next-name */ b: 'x' /* object-close */} /* outer-comma */, /* last */ " \
      "null /* outer-close */] /* eof */ "
    expected = lexer_tokens(source, preserve_trivia: true)
      .flat_map(&:leading_trivia)
      .map { |trivia| trivia_signature(trivia) }
      .sort_by { |kind, start_byte, end_byte, _raw| [start_byte, end_byte, kind.to_s] }
    actual = exposed_trivia(JSON5.parse_document(source))
      .map { |trivia| trivia_signature(trivia) }
      .sort_by { |kind, start_byte, end_byte, _raw| [start_byte, end_byte, kind.to_s] }

    expect(actual).to eq(expected)
  end

  it "associates trivia on both sides of nested punctuation and closings" do
    source = "[1 /* before-array-comma */, /* after-array-comma */ " \
      "{a /* before-colon */ : /* after-colon */ true /* before-member-comma */, " \
      "/* after-member-comma */ b: [2 /* before-inner-close */] /* before-object-close */}" \
      " /* before-outer-close */]"
    outer = JSON5.parse_document(source).root
    object = outer.elements.last
    first, second = object.members
    inner = second.value

    expect(outer.element_trailing_trivia.first.map(&:raw).join).to include("before-array-comma")
    expect(object.leading_trivia.map(&:raw).join).to include("after-array-comma")
    expect(first.colon_leading_trivia.map(&:raw).join).to include("before-colon")
    expect(first.value.leading_trivia.map(&:raw).join).to include("after-colon")
    expect(first.trailing_trivia.map(&:raw).join).to include("before-member-comma")
    expect(second.name.leading_trivia.map(&:raw).join).to include("after-member-comma")
    expect(inner.trailing_trivia.map(&:raw).join).to include("before-inner-close")
    expect(object.trailing_trivia.map(&:raw).join).to include("before-object-close")
    expect(outer.trailing_trivia.map(&:raw).join).to include("before-outer-close")
  end

  it "reports Input-compatible line and column positions for every byte offset" do
    source = "/*aé\r\nb\nc\rD\u2028é\u2029z*/null"
    line_map = JSON5.parse_document(source).line_map

    expect((0..source.bytesize).map { |offset| line_map.line_column(offset) })
      .to eq((0..source.bytesize).map { |offset| JSON5::Input.position_for(source, offset) })
    expect(line_map.line_column(0)).to eq([1, 1])
    expect(line_map.line_column(source.bytesize)).to eq([6, 8])
    expect(line_map.position(15)).to eq(JSON5::Input::Position.new(15, 5, 1))
    expect(line_map).to be_frozen
    expect { line_map.line_column(-1) }.to raise_error(RangeError, /outside the source/)
    expect { line_map.position(1.5) }.to raise_error(TypeError, /Integer/)
  end

  it "records immutable absolute byte spans for every string escape" do
    source = "['a\\n\\x41\\u0042\\" + "\r\n" + "b\\" + "\u2028" + "c']"
    string = JSON5.parse_document(source, diagnostics: :ignore).root.elements.first

    expect(string.escape_spans.map { |span| [span.start_byte, span.end_byte] })
      .to eq([[3, 5], [5, 9], [9, 15], [15, 18], [19, 23]])
    expect(string.escape_spans.map { |span| source.byteslice(span.start_byte...span.end_byte) })
      .to eq(["\\n", "\\x41", "\\u0042", "\\\r\n", "\\\u2028"])
    expect(string.escape_spans).to be_frozen
    expect(string.escape_spans).to all(be_frozen)
  end

  it "keeps the owned source and complete node graph immutable" do
    source = String.new("[{a: 'x\\n'}, 2]")
    document = JSON5.parse_document(source)
    nodes = [document.root]
    nodes.concat(document.root.elements)
    nodes.concat(document.root.elements.first.members)
    nodes.concat(document.root.elements.first.members.flat_map { |member| [member.name, member.value] })

    source.replace("null")
    expect(document.source).to eq("[{a: 'x\\n'}, 2]")
    expect(document.source).to be_frozen
    expect(nodes.map(&:source).uniq).to eq([document.source])
    expect(document).to be_frozen
    expect(nodes).to all(be_frozen)
    expect(document.root.elements).to be_frozen
    expect(document.root.elements.first.members).to be_frozen
  end

  it "owns strings reachable through diagnostics" do
    filename = String.new("before.json5")
    document = JSON5.parse_document("'\u2028'", filename: filename, diagnostics: [])

    filename.replace("after.json5")
    expect(document.diagnostics.first.filename).to eq("before.json5")
    expect(document.diagnostics.first.filename).to be_frozen
  end

  it "keeps caller-owned diagnostic sink contents outside the document" do
    foreign = String.new("before")
    sink = [foreign]
    document = JSON5.parse_document("'a\u2028b'", diagnostics: sink)

    foreign.replace("after")
    expect(sink.first).to eq("after")
    expect(document.diagnostics.length).to eq(1)
    expect(document.diagnostics.first).to equal(sink.last)
    expect(document.diagnostics.first).to be_a(JSON5::Diagnostic)
  end
end
