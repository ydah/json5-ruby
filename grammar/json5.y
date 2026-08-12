class JSON5::GeneratedParser
token STRING NUMBER IDENTIFIER_NAME TRUE FALSE NULL INFINITY NAN
start json5_text
expect 0
options no_result_var
rule
  json5_text
    : value { result = val[0] }

  value
    : object { result = val[0] }
    | array { result = val[0] }
    | STRING { result = @builder.string(val[0]) }
    | NUMBER { result = @builder.number(val[0]) }
    | TRUE { result = @builder.literal(val[0], true) }
    | FALSE { result = @builder.literal(val[0], false) }
    | NULL { result = @builder.literal(val[0], nil) }
    | INFINITY { result = @builder.number(val[0]) }
    | NAN { result = @builder.number(val[0]) }

  object
    : '{' '}' { result = @builder.object([], val[0], val[1]) }
    | '{' members '}' { result = @builder.object(val[1], val[0], val[2]) }
    | '{' members ',' '}' { result = @builder.object(val[1], val[0], val[3], val[2]) }

  members
    : member { result = @builder.member_list(val[0]) }
    | members ',' member { result = @builder.append_member(val[0], val[2], val[1]) }

  member
    : member_name ':' value { result = @builder.member(val[0], val[1], val[2]) }

  member_name
    : STRING { result = @builder.member_name(val[0]) }
    | IDENTIFIER_NAME { result = @builder.member_name(val[0]) }
    | TRUE { result = @builder.member_name(val[0]) }
    | FALSE { result = @builder.member_name(val[0]) }
    | NULL { result = @builder.member_name(val[0]) }
    | INFINITY { result = @builder.member_name(val[0]) }
    | NAN { result = @builder.member_name(val[0]) }

  array
    : '[' ']' { result = @builder.array([], val[0], val[1]) }
    | '[' elements ']' { result = @builder.array(val[1], val[0], val[2]) }
    | '[' elements ',' ']' { result = @builder.array(val[1], val[0], val[3], val[2]) }

  elements
    : value { result = @builder.element_list(val[0]) }
    | elements ',' value { result = @builder.append_element(val[0], val[2], val[1]) }
end
---- inner
def initialize(lexer, builder)
  @lexer = lexer
  @builder = builder
  super()
end

def parse_tokens
  do_parse
end

def next_token
  token = @lexer.next_token
  @builder.observe_token(token)
  return false if token.kind == :EOF

  payload = if token.kind.is_a?(String)
              @builder.retain_punctuation_tokens? ? token : nil
            else
              token.value
            end
  [token.kind, payload]
end
---- footer
