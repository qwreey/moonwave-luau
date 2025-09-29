--!nocheck
--!native

-- TODO: external
-- TODO: moonwave_high_interface
-- TODO: split if too kind tag in one block

-- AS keyword
-- typeof keyword
-- TODO: ...T, T..., (...: string): string

local parser = require("./parser-lua")

--#region Utility functions
local function errline(line: number): string
	return `[line: {line}]`
end
local function stripWhitespaces(str: string): string
	return string.gsub(string.gsub(str, "^%s+", ""), "%s+$", "")
end
local function getOrCreateTable<T>(items: T & {}, key: string): { any }
	local t = items[key]
	if t then
		return t
	end
	t = {}
	items[key] = t
	return t
end
local function setOrConcatString(items: { any }, key: string, content: string)
	local str = items[key]
	if str then
		items[key] = `{str}\n{content}`
	else
		items[key] = content
	end
end
local function count_newlines(str: string, startAt: number?, endAt: number?): string
	local count = 0
	local pos = startAt or 1
	endAt = endAt or #str
	while true do
		pos = string.find(str, "\n", pos)
		if not pos then
			break
		end
		if pos > endAt then
			break
		end
		pos += 1
		count += 1
	end
	return count
end
local function deindentInner(line: string): string
	return `\n{line}`
end
local function deindent(str: string, indent: string): string
	return string.gsub(str, `\n{indent}([^\n]+)`, deindentInner)
end
--#endregion Utility functions

--#region type, luau type parser
local type_luau_keywords = {
	["local"] = true,
	["function"] = true,
	["type"] = true,
	["export"] = true,
	["return"] = true,
	["end"] = true,
	["if"] = true,
	["while"] = true,
	["for"] = true,
	["until"] = true,
	["repeat"] = true,
	["continue"] = true,
}
local TOKEN_NAME = 1
local TOKEN_OR = 2
local TOKEN_AND = 3
local TOKEN_INTERFACE = 4
local TOKEN_WHITESPACE = 5
local TOKEN_NEWLINE = 6
local TOKEN_BRACKET_OPEN = 7
local TOKEN_BRACKET_CLOSE = 8
local TOKEN_BRACKET_INNER = 9
local TOKEN_FUNC = 10
local TOKEN_GENERIC_NAME = 11
local TOKEN_NULLABLE = 12
local GENERIC_START = 1
local GENERIC_END = 2
local GENERIC_DELIMITER = 3
local GENERIC_ARGUMENT = 4
local GENERIC_WHITESPACE = 5
local GENERIC_NEWLINE = 6
local GENERIC_VARARG = 7
local GENERIC_PACK = 8
local IFITEM_KEY_OPEN = 1
local IFITEM_KEY_CLOSE = 2
local IFITEM_KEY = 3
local IFITEM_STRING_KEY = 4
local IFITEM_COLON = 5
local IFITEM_VALUE = 6
local IFITEM_WHITESPACE = 7
local IFITEM_NEWLINE = 8
local INTERFACE_OPEN = 1
local INTERFACE_CLOSE = 2
local INTERFACE_ITEM = 3
local INTERFACE_DELIMITER = 4
local INTERFACE_WHITESPACE = 5
local INTERFACE_NEWLINE = 6
local FUNC_ARROW = 1
local FUNC_WHITESPACE = 2
local FUNC_NEWLINE = 3
local FUNC_BRACKET_OPEN = 4
local FUNC_BRACKET_CLOSE = 5
local FUNC_ARGNAME = 6
local FUNC_ARGTYPE = 7
local FUNC_DELIMITER = 8
local FUNC_COLON = 9
local FUNC_RETTYPE = 10
local FUNC_VARARG = 11
local FUNC_PACK = 12
local FUNC_VARNAME = 13
local type_parser
type_parser = parser.createParser({
	--#region Interface
	"{",
	interface_parser = parser.createParser({
		-- EOF
		"}",
		function(self, _str, _pos, _startAt, endAt)
			table.insert(self.items, { type = INTERFACE_CLOSE })
			return endAt + 1, true
		end,

		colon_parser = parser.createParser({
			"\n",
			function(self, _str, _pos, _startAt, endAt)
				table.insert(self.items, { type = IFITEM_NEWLINE })
				return endAt + 1
			end,
			"([\t ]+)",
			function(self, _str, _pos, _startAt, endAt, value)
				table.insert(self.items, { type = IFITEM_WHITESPACE, value = value })
				return endAt + 1
			end,
			":",
			function(self, _str, _pos, _startAt, endAt)
				table.insert(self.items, { type = IFITEM_COLON })
				return endAt + 1, true
			end,
			init = function(self, _str, pos, items)
				self.items = items
			end,
		}),

		-- [string]: string
		"%[",
		close_parser = parser.createParser({
			"\n",
			function(self, _str, _pos, _startAt, endAt)
				table.insert(self.items, { type = IFITEM_NEWLINE })
				return endAt + 1
			end,
			"([\t ]+)",
			function(self, _str, _pos, _startAt, endAt, value)
				table.insert(self.items, { type = IFITEM_WHITESPACE, value = value })
				return endAt + 1
			end,
			"%]",
			function(self, _str, _pos, _startAt, endAt)
				table.insert(self.items, { type = IFITEM_KEY_CLOSE })
				return endAt + 1, true
			end,
			init = function(self, _str, pos, items)
				self.items = items
			end,
		}),
		function(self, str, _pos, _startAt, endAt)
			if not self.available then
				error("A delimiter ',' not provided between interface fields")
			end
			local keyType, keyTypeEndAt = self.super(str, endAt + 1)
			local value = {
				{ type = IFITEM_KEY_OPEN },
				{ type = IFITEM_KEY, value = keyType },
			}
			local _close, closeEndAt = self:close_parser(str, keyTypeEndAt + 1, value)
			local _colon, colonEndAt = self:colon_parser(str, closeEndAt + 1, value)
			local valueType, valueTypeEndAt = self.super(str, colonEndAt + 1)
			table.insert(value, {
				type = IFITEM_VALUE,
				value = valueType,
			})
			self.available = false
			table.insert(self.items, {
				type = INTERFACE_ITEM,
				value = value,
			})
			return valueTypeEndAt + 1
		end,

		-- key: string
		"([_%a][%w_]*)()[\n\t ]*:",
		function(self, str, _pos, _startAt, endAt, key, colonStartAt)
			if not self.available then
				error("A delimiter ',' not provided between interface fields")
			end
			local value = {
				{ type = IFITEM_STRING_KEY, value = key },
			}
			
			local _colon, colonEndAt = self:colon_parser(str, colonStartAt, value)
			local valueType, valueTypeEndAt = self.super(str, colonEndAt + 1)
			table.insert(value, {
				type = IFITEM_VALUE,
				value = valueType,
			})
			self.available = false
			table.insert(self.items, {
				type = INTERFACE_ITEM,
				value = value,
			})
			return valueTypeEndAt + 1
		end,

		-- Delimiter
		",",
		function(self, _str, _pos, _startAt, endAt)
			if self.available then
				error("A delimiter ',' has been entered where a delimiter is not needed.")
			end
			self.available = true
			table.insert(self.items, {
				type = INTERFACE_DELIMITER,
			})
			return endAt + 1
		end,

		-- Newline
		"\n",
		function(self, _str, _pos, _startAt, endAt)
			table.insert(self.items, { type = INTERFACE_NEWLINE })
			return endAt + 1
		end,

		-- Whitespaces
		"([\t ]+)",
		function(self, _str, _pos, _startAt, endAt, value)
			table.insert(self.items, { type = INTERFACE_WHITESPACE, value = value })
			return endAt + 1
		end,

		-- string
		"()",
		function(self, str, pos, startAt, endAt)
			if not self.available then
				error("A delimiter ',' not provided between interface fields")
			end
			local valueType, valueTypeEndAt = self.super(str, startAt)
			self.available = false
			table.insert(self.items, {
				type = INTERFACE_ITEM,
				value = {{ type = IFITEM_VALUE, value = valueType }},
			})
			return valueTypeEndAt + 1
		end,

		init = function(self)
			self.available = true
			self.items = { { type = INTERFACE_OPEN } }
		end,
	}),
	function(self, str, pos, startAt, endAt)
		if not self.available then
			return self.lastPos + 1, true
		end
		if self.deferred_generic then
			error("Generics cannot precede interface")
		end
		local interface, interfaceEndAt = self:interface_parser(str, endAt + 1)
		table.insert(self.items, {
			type = TOKEN_INTERFACE,
			value = interface.items,
		})
		self.lastPos = interfaceEndAt + 1
		self.available = false
		return interfaceEndAt + 1
	end,
	--#endregion Interface

	--#region Generics
	"([ \t\n]*)<",
	generic_parser = parser.createParser({
		-- TODO: comment
		whitespace_parser = parser.createParser({
			"([ \t]+)",
			function(self, str, pos, startAt, endAt, value)
				table.insert(self.items, {
					type = GENERIC_WHITESPACE,
					value = value,
				})
			end,
			"\n",
			function(self, str, pos, startAt, endAt)
				if self.parent then
					self.parent.line += 1
				end
				table.insert(self.items, { type = GENERIC_NEWLINE })
			end,
			init = function(self, _str, pos, items)
				self.items = items
			end,
			noEOF = true,
		}),

		-- Whitespaces
		"([ \t]+)",
		function(self, str, pos, startAt, endAt, value)
			table.insert(self.items, {
				type = GENERIC_WHITESPACE,
				value = value,
			})
		end,

		-- Newline
		"\n",
		function(self, str, pos, startAt, endAt)
			self.line += 1
			table.insert(self.items, { type = GENERIC_NEWLINE })
		end,

		-- Delimiter
		",",
		function(self, str, pos, startAt, endAt)
			if self.available then
				error("A delimiter ',' has been entered where a delimiter is not needed.")
			end
			self.available = true
			table.insert(self.items, { type = GENERIC_DELIMITER })
		end,

		-- EOF
		">([ \t\n]*)",
		function(self, str, pos, startAt, endAt, whitespaces)
			if self.available then
				error("Generic terminated when generic parameter was expected.")
			end
			table.insert(self.items, { type = GENERIC_END })
			self:whitespace_parser(whitespaces, 1, self.items)
			return endAt + 1, true
		end,

		-- Name
		"([_%a][%w_]*)",
		function(self, str, pos, startAt, endAt, value)
			if not self.available then
				error("A delimiter ',' not provided between generic parameters")
			end
			self.available = false
			self.generic_names[value] = true
			table.insert(self.items, {
				type = GENERIC_ARGUMENT,
				value = value,
			})
		end,

		"%.%.%.",
		function(self, str, pos, startAt, endAt)
			if not self.available then
				if self.vararg then
					error("The variable arguments syntax and the type pack syntax cannot be used together")
				end
				table.insert(self.items, { type = GENERIC_PACK })
				return endAt + 1
			end
			if self.vararg then
				error("The variable arguments syntax cannot appear twice")
			end
			if not self.isArgument then
				error("The variable arguments syntax cannot be used in generic declarations")
			end
			table.insert(self.items, { type = GENERIC_VARARG })
			self.vararg = true
			return endAt + 1
		end,

		init = function(self, _str, pos, options)
			self.available = true
			self.line = 0
			self.items = options.items
			self.isArgument = options.isArgument
			self.generic_names = {}
			table.insert(self.items, { type = GENERIC_START })
		end,
		stop = function(self)
			return self.generic_names
		end,
	}),
	function(self, str, pos, startAt, endAt, whitespaces)
		local generic = {}
		self.generic_parser.whitespace_parser(whitespaces, 1, generic)
		local lastItem = self.items[#self.items]
		local isArgument = lastItem and lastItem.type == TOKEN_NAME
		local generic_names, genericEndAt = self:generic_parser(str, endAt + 1, {
			isArgument = isArgument,
			items = generic,
		})
		if isArgument then
			self.lastPos = genericEndAt + 1
			lastItem.generic = generic
		elseif not self.available then
			error("Unexpected generic started")
		else
			self.deferred_generic_names = generic_names
			self.deferred_generic = generic
		end
		return genericEndAt + 1
	end,
	--#endregion Generics

	--#region Operators, allow next object
	"|",
	function(self, str, pos, startAt, endAt)
		if self.disable_operators then
			return startAt, true
		end
		if self.available then
			error("The '|' operator cannot be used because there is no preceding type.")
		end
		if self.deferred_generic then
			error("The '|' operator cannot follow a generic.") -- unsolved generic
		end
		self.available = true
		table.insert(self.items, {
			type = TOKEN_OR,
		})
		return endAt + 1
	end,
	"&",
	function(self, str, pos, startAt, endAt)
		if self.disable_operators then
			return startAt, true
		end
		if self.available then
			error("The '&' operator cannot be used because there is no preceding type.")
		end
		if self.deferred_generic then
			error("The '&' operator cannot follow a generic.")
		end
		self.lastPos = endAt + 1
		self.available = true
		table.insert(self.items, {
			type = TOKEN_AND,
		})
		return endAt + 1
	end,
	--#endregion Operators, allow next object

	--#region Whitespaces
	-- Whitespaces
	"([ \t]+)",
	function(self, str, pos, startAt, endAt, value)
		table.insert(self.items, {
			type = TOKEN_WHITESPACE,
			value = value
		})
		self.lastPos = endAt + 1
		return endAt + 1
	end,
	-- New lines
	"\n",
	function(self, str, pos, startAt, endAt)
		self.lastPos = endAt + 1
		table.insert(self.items, {
			type = TOKEN_NEWLINE,
		})
		return endAt + 1
	end,
	--#endregion Whitespaces

	-- Named type (eg: string)
	"([_%a][%w_]*)",
	function(self, str, pos, startAt, endAt, value)
		if not self.available then
			return self.lastPos + 1, true
		end
		if self.deferred_generic then
			error("Generics cannot precede type names")
		end
		-- Got luau keyword, stop type parsing
		if type_luau_keywords[value] then
			return self.lastPos + 1, true
		end
		self.lastPos = endAt + 1
		self.available = false
		table.insert(self.items, {
			type = (
				if
					self.generic_names
					and self.generic_names[value]
				then TOKEN_GENERIC_NAME
				else TOKEN_NAME
			),
			value = value,
		})
		return endAt + 1
	end,

	"%?",
	function(self, str, pos, startAt, endAt)
		if self.disable_operators then
			return startAt, true
		end
		if self.available then
			error("The '?' operator cannot be used because there is no preceding type.")
		end
		if self.deferred_generic then
			error("The '?' operator cannot follow a generic.")
		end
		self.lastPos = endAt + 1
		table.insert(self.items, {
			type = TOKEN_NULLABLE,
		})
		return endAt + 1
	end,

	parser.luaStrings(function() end),

	func_argument_parser = parser.createParser({
		whitespace_parser = parser.createParser({
			"([ \t]+)",
			function(self, str, pos, startAt, endAt, value)
				table.insert(self.items, {
					type = FUNC_WHITESPACE,
					value = value,
				})
			end,
			"\n",
			function(self, str, pos, startAt, endAt)
				table.insert(self.items, { type = FUNC_NEWLINE })
			end,
			init = function(self, _str, pos, items)
				self.items = items
			end,
			noEOF = true,
		}),
		push_item = function(self, str, startAt)
			if not self.available then
				error("A delimiter ',' not provided between function arguments")
			end
			local argType, argTypeEndAt = self.super(str, startAt, {
				generic_names = (
					if
						self.parent
						and self.parent.deferred_generic
					then self.parent.deferred_generic_names
					else nil
				),
			})
			if #argType == 0 then
				error("More arguments expected, but got none")
			end
			table.insert(self.items, { type = FUNC_ARGTYPE, value = argType })
			self.available = false
			return argTypeEndAt
		end,

		"([ \t]+)",
		function(self, str, pos, startAt, endAt, value)
			table.insert(self.items, {
				type = FUNC_WHITESPACE,
				value = value,
			})
		end,
		"\n",
		function(self, str, pos, startAt, endAt)
			table.insert(self.items, { type = FUNC_NEWLINE })
		end,

		-- Name argument
		"([_%a][%w_]*)([\n\t ]*):",
		function(self, str, pos, startAt, endAt, argName, whitespaces)
			table.insert(self.items, { type = FUNC_ARGNAME, value = argName })
			self.whitespace_parser(whitespaces, 1, self.items)
			table.insert(self.items, { type = FUNC_COLON })
			local argTypeEndAt = self:push_item(str, endAt + 1)
			return argTypeEndAt + 1
		end,

		-- Delimiter
		",",
		function(self)
			if self.vararg then
				error("The variable arguments must be the last")
			end
			self.delimiter = true
			if self.available then
				error("A delimiter ',' has been entered where a delimiter is not needed.")
			end
			self.available = true
			self.vararg = false
			table.insert(self.items, { type = FUNC_DELIMITER })
		end,

		-- EOF
		"%)",
		function(self, str, pos, startAt, endAt)
			if self.delimiter and self.available then
				error("Function arguments are closed when more function arguments are expected.")
			end
			table.insert(self.items, { type = FUNC_BRACKET_CLOSE })
			return endAt + 1, true
		end,

		"%.%.%.([\n\t ]*):",
		function(self, str, pos, startAt, endAt, whitespaces)
			if not self.allow_varname then
				error("The named variable arguments is not allowed")
			end
			table.insert(self.items, { type = FUNC_VARNAME })
			self.whitespace_parser(whitespaces, 1, self.items)
			table.insert(self.items, { type = FUNC_COLON })
			local argTypeEndAt = self:push_item(str, endAt + 1)
			return argTypeEndAt + 1
		end,
		"%.%.%.",
		function(self, str, pos, startAt, endAt)
			if not self.available then
				if self.vararg then
					error("The variable arguments syntax and the type pack syntax cannot be used together")
				end
				table.insert(self.items, { type = FUNC_PACK })
				return endAt + 1
			end
			if self.vararg then
				error("The variable arguments syntax cannot appear twice")
			end
			table.insert(self.items, { type = FUNC_VARARG })
			self.vararg = true
			return endAt + 1
		end,

		"()",
		function(self, str, pos, startAt, endAt)
			local argTypeEndAt = self:push_item(str, endAt + 1)
			return argTypeEndAt + 1
		end,

		init = function(self, _str, pos, options)
			if options then
				self.allow_varname = options.allow_varname
				self.items = options.items
			end
			self.available = true
		end
	}),
	func_return_parser = parser.createParser({
		push_item = function(self, str, startAt)
			if not self.available then
				error("A delimiter ',' not provided between function returns")
			end
			self.available = false
			local returnType, returnTypeEndAt = self.super(str, startAt, {
				generic_names = (
					if
						self.parent
						and self.parent.deferred_generic
					then self.parent.deferred_generic_names
					else nil
				),
			})
			table.insert(self.items, { type = FUNC_RETTYPE, value = returnType })
			return returnTypeEndAt
		end,
		check_varret_got_type = function(self)

		end,

		"([ \t]+)",
		function(self, str, pos, startAt, endAt, value)
			table.insert(self.items, {
				type = FUNC_WHITESPACE,
				value = value,
			})
		end,
		"\n",
		function(self, str, pos, startAt, endAt)
			table.insert(self.items, { type = FUNC_NEWLINE })
		end,

		"%.%.%.",
		function(self, str, pos, startAt, endAt)
			if not self.available then
				if self.vararg then
					error("The variable returns syntax and the type pack syntax cannot be used together")
				end
				table.insert(self.items, { type = FUNC_PACK })
				return endAt + 1
			end
			if self.vararg then
				error("The variable returns syntax cannot appear twice")
			end
			table.insert(self.items, { type = FUNC_VARARG })
			self.vararg = true
			return endAt + 1
		end,

		"%(",
		function(self, str, pos, startAt, endAt)
			if self.multi then
				local returnTypeEndAt = self:push_item(str, startAt)
				return returnTypeEndAt + 1
			end
			self.multi = true
			table.insert(self.items, { type = FUNC_BRACKET_OPEN })
			return endAt + 1
		end,

		-- Multi EOF
		"%)",
		function(self, str, pos, startAt, endAt)
			if not self.multi then
				error("Function return bracket match failed")
				return startAt, true
			end
			if self.available and self.delimiter then
				error("Function returns are closed when more function returns are expected.")
			end
			if self.available and self.vararg then
				error("The variable returns syntax requires a type")
			end
			table.insert(self.items, { type = FUNC_BRACKET_CLOSE })
			return endAt + 1, true
		end,

		-- Delimiter
		",",
		function(self, str, pos, startAt, endAt)
			if not self.multi then
				if self.available and self.vararg then
					error("The variable returns syntax requires a type")
				end
				return startAt, true
			end
			if self.vararg then
				error("The variable returns must be the last")
			end
			self.delimiter = true
			if self.available then
				error("A delimiter ',' has been entered where a delimiter is not needed.")
			end
			self.available = true
			table.insert(self.items, { type = FUNC_DELIMITER })
			return endAt + 1
		end,

		"()",
		function(self, str, pos, startAt, endAt)
			if (not self.multi) and (not self.available) then
				return startAt, true
			end
			local returnTypeEndAt = self:push_item(str, startAt)
			return returnTypeEndAt + 1
		end,

		init = function(self, _str, pos, items)
			self.items = items
			self.available = true
		end,
	}),

	"%(", -- push 'inner'
	-- todo: show error unclosed with lineno
	-- todo: comment
	get_inner_end = parser.createParser({
		parser.luaStrings(function() end),
		"%(",
		function(self, str, pos, startAt, endAt)
			self.level += 1
		end,
		"%)",
		function(self, str, pos, startAt, endAt)
			local level = self.level - 1
			self.level = level
			if level == 0 then
				return endAt + 1, true
			end
			return endAt + 1
		end,
		init = function(self, _str, _pos)
			self.level = 1
		end,
		orphans = function(self) end,
	}),
	func_arrow = parser.createParser({
		"([ \t]+)",
		function(self, str, pos, startAt, endAt, value)
			table.insert(self.items, { type = FUNC_WHITESPACE, value = value })
			self.arrow = true
			return endAt + 1
		end,
		"\n",
		function(self, str, pos, startAt, endAt)
			table.insert(self.items, { type = FUNC_NEWLINE })
			self.arrow = true
			return endAt + 1
		end,
		"%->",
		function(self, str, pos, startAt, endAt)
			table.insert(self.items, { type = FUNC_ARROW })
			self.arrow = true
			return endAt + 1, true
		end,
		"()",
		function(self, str, pos, startAt, endAt)
			return endAt + 1, true
		end,
		init = function(self)
			self.items = {}
		end,
		noEOF = true,
	}),
	function(self, str, pos, startAt, endAt)
		local _, innerEndAt = self:get_inner_end(str, endAt + 1)
		local arrow, arrowEndAt = self:func_arrow(str, innerEndAt + 1)
		if arrow.arrow then
			self:init_deferred_generic_names()
			local value = { { type = FUNC_BRACKET_OPEN } }
			local argsType, _argsTypeEndAt = self:func_argument_parser(str, startAt + 1, {
				items = value
			})
			table.insert(argsType, { type = FUNC_BRACKET_CLOSE })
			table.move(arrow.items, 1, #arrow.items, #value+1, value)
			local _returnType, returnTypeEndAt = self:func_return_parser(str, arrowEndAt + 1, value)
			table.insert(self.items, {
				type = TOKEN_FUNC,
				value = value,
				generic = self.deferred_generic,
			})
			self.deferred_generic = nil
			self.lastPos = returnTypeEndAt + 1
			self.available = false
			return returnTypeEndAt + 1
		else
			if self.deferred_generic then
				error("Generics cannot precede brackets")
			end
			local innerType, _innerTypeEndAt = type_parser(str, startAt + 1)
			table.insert(self.items, { type = TOKEN_BRACKET_OPEN })
			table.insert(self.items, { type = TOKEN_BRACKET_INNER, value = innerType })
			table.insert(self.items, { type = TOKEN_BRACKET_CLOSE })
			self.lastPos = innerEndAt + 1
			self.available = false
			return innerEndAt + 1
		end
	end,

	init_deferred_generic_names = function(self)
		if (not self.generic_names) and (not self.deferred_generic) then
			return
		end
		for name in pairs(self.generic_names) do
			self.deferred_generic_names[name] = true
		end
	end,
	init = function(self, _str, pos, options)
		self.line = 1
		self.items = {}
		if options then
			self.linemaps = options.linemaps
			self.disable_operators = options.disable_operators
			self.generic_names = options.generic_names
		end
		if not self.generic_names then
			self.generic_names = {}
		end
		self.available = true
		self.deferred_generic = nil
		self.deferred_generic_names = nil
		self.lastPos = pos
	end,
	"()",
	function(self, str, pos, startAt, endAt)
		return self.lastPos, true
	end,
	stop = function(self)
		return self.items
	end,

	noEOF = true,
	-- "^%s*local%s+([_%a][_%w]*)%s+=%s+function",
})
--#endregion type

--#region type render
export type type_ifitem = {}
export type type_token = { value: any, type: number }
local type_render = {}
function type_render.interface_item(buf, item)
	for _, token in ipairs(item) do
		local ttype = token.type
		if ttype == IFITEM_COLON then
			table.insert(buf, '<span class="t-iface-item-colon">:</span>')
		elseif ttype == IFITEM_KEY_CLOSE then
			table.insert(buf, '<span class="t-iface-item-key-close">]</span>')
		elseif ttype == IFITEM_KEY_OPEN then
			table.insert(buf, '<span class="t-iface-item-key-open">[</span>')
		elseif ttype == IFITEM_NEWLINE then
			table.insert(buf, '<br/>')
		elseif ttype == IFITEM_STRING_KEY then
			table.insert(buf, `<span class="t-iface-item-string-key">{token.value}</span>`)
		elseif ttype == IFITEM_WHITESPACE then
			table.insert(buf, `<span class="t-iface-item-whitespace">{token.value}</span>`)
		elseif ttype == IFITEM_KEY then
			type_render.type(buf, token.value)
		elseif ttype == IFITEM_VALUE then
			type_render.type(buf, token.value)
		end
	end
end
function type_render.interface(buf, item)
	for _, token in ipairs(item) do
		local ttype = token.type
		if ttype == INTERFACE_OPEN then
			table.insert(buf, '<span class="t-iface-open">{</span>')
		elseif ttype == INTERFACE_CLOSE then
			table.insert(buf, '<span class="t-iface-close">}</span>')
		elseif ttype == INTERFACE_DELIMITER then
			table.insert(buf, '<span class="t-iface-delimiter">,</span>')
		elseif ttype == INTERFACE_NEWLINE then
			table.insert(buf, '<br/>')
		elseif ttype == INTERFACE_WHITESPACE then
			table.insert(buf, `<span class="t-iface-whitespace">{token.value}</span>`)
		elseif ttype == INTERFACE_ITEM then
			type_render.interface_item(buf, token.value)
		end
	end
end
function type_render.generic(buf, generic)
	for _, token in ipairs(generic) do
		if token.type == GENERIC_WHITESPACE then
			table.insert(buf, `<span class="t-generic-whitespace">{token.value}</span>`)
		elseif token.type == GENERIC_DELIMITER then
			table.insert(buf, '<span class="t-generic-delimiter">,</span>')
		elseif token.type == GENERIC_ARGUMENT then
			table.insert(buf, `<span class="t-generic-argument">{token.value}</span>`)
		elseif token.type == GENERIC_NEWLINE then
			table.insert(buf, '<br/>')
		elseif token.type == GENERIC_START then
			table.insert(buf, '<span class="t-generic-start">&lt;</span>')
		elseif token.type == GENERIC_END then
			table.insert(buf, '<span class="t-generic-end">&gt;</span>')
		elseif token.type == GENERIC_VARARG then
			table.insert(buf, '<span class="t-generic-vararg">...</span>')
		elseif token.type == GENERIC_PACK then
			table.insert(buf, '<span class="t-generic-pack">...</span>')
		end
	end
end
function type_render.func(buf, item)
	for _, token in ipairs(item) do
		if token.type == FUNC_WHITESPACE then
			table.insert(buf, `<span class="t-func-whitespace">{token.value}</span>`)
		elseif token.type == FUNC_NEWLINE then
			table.insert(buf, '<br/>')
		elseif token.type == FUNC_ARGNAME then
			table.insert(buf, `<span class="t-func-arg-name">{token.value}</span>`)
		elseif token.type == FUNC_ARGTYPE then
			type_render.type(buf, token.value)
		elseif token.type == FUNC_ARROW then
			table.insert(buf, '<span class="t-func-arrow">-&gt;</span>')
		elseif token.type == FUNC_BRACKET_CLOSE then
			table.insert(buf, '<span class="t-func-bracket-close">)</span>')
		elseif token.type == FUNC_BRACKET_OPEN then
			table.insert(buf, '<span class="t-func-bracket-start">(</span>')
		elseif token.type == FUNC_COLON then
			table.insert(buf, '<span class="t-func-colon">:</span>')
		elseif token.type == FUNC_DELIMITER then
			table.insert(buf, '<span class="t-func-delimiter">,</span>')
		elseif token.type == FUNC_RETTYPE then
			type_render.type(buf, token.value)
		elseif token.type == FUNC_VARARG then
			table.insert(buf, '<span class="t-func-vararg">...</span>')
		elseif token.type == FUNC_PACK then
			table.insert(buf, '<span class="t-func-pack">...</span>')
		end
	end
end
function type_render.type(buf, item)
	for _, token in ipairs(item) do
		if token.type == TOKEN_NULLABLE then
			table.insert(buf, '<span class="t-nullable">?</span>')
		elseif token.type == TOKEN_AND then
			table.insert(buf, '<span class="t-and">&amp;</span>')
		elseif token.type == TOKEN_OR then
			table.insert(buf, '<span class="t-or">|</span>')
		elseif token.type == TOKEN_NAME then
			table.insert(buf, `<span class="t-name">{token.value}</span>`)
			if token.generic then
				type_render.generic(buf, token.generic)
			end
		elseif token.type == TOKEN_GENERIC_NAME then
			table.insert(buf, `<span class="t-generic-name">{token.value}</span>`)
			if token.generic then
				type_render.generic(buf, token.generic)
			end
		elseif token.type == TOKEN_WHITESPACE then
			table.insert(buf, `<span class="t-whitespace">{token.value}</span>`)
		elseif token.type == TOKEN_NEWLINE then
			table.insert(buf, '<br/>')
		elseif token.type == TOKEN_INTERFACE then
			type_render.interface(buf, token.value)
		elseif token.type == TOKEN_BRACKET_CLOSE then
			table.insert(buf, '<span class="t-bracket-close">{</span>')
		elseif token.type == TOKEN_BRACKET_OPEN then
			table.insert(buf, '<span class="t-bracket-close">}</span>')
		elseif token.type == TOKEN_BRACKET_INNER then
			type_render.type(buf, token.value)
		elseif token.type == TOKEN_FUNC then
			if token.generic then
				type_render.generic(buf, token.generic)
			end
			type_render.func(buf, token.value)
		end
	end
end
function type_render.render(tree)
	local buf = {}
	type_render.type(buf, tree)
	return table.concat(buf)
end
--#endregion type render

--#region raw, read from raw content string
-- Parse --[=[(.*)]=] segment, and save underlines for type extracting
-- RawFile => { "comment", ... }
local moonwave_raw = parser.createParser({
	-- TODO: --[[]] support
	-- TODO: `` support
	-- TODO: luastring error check

	--#region Blocked declare
	"%-%-%[=%[([\n%s]-\n)(%s*)",
	block_parser = parser.createParser({ -- get inside content
		-- EOF
		"[ \t]*%]=%][ \t]*(\n?)",
		function(self, str, pos, startAt, endAt, newline)
			self.eof = true
			if newline == "\n" then
				self.newline = true
			end
			return endAt + 1, true
		end,
		orphans = function(self, str)
			self.content = str
		end,
		stop = function(self)
			if not self.eof then
				error(`{errline(self.parent.line)} comment block \`--[=[\` started but not closed`)
			end
			if not self.content then
				self.content = ""
			end
			return self
		end,
		noEOF = true,
	}),
	function(self, str, pos, startAt, endAt, newlines, indent)
		-- Process deferred inline and underline if possible
		self:process_deferred_inline()
		self:process_underline()

		-- Count heading newlines
		self.line += count_newlines(newlines)

		-- Get deindented content (measured by first comment line)
		local block, blockEndAt = self:block_parser(str, endAt + 1)
		local content = deindent(block.content, indent)

		-- Push comment linemap
		local linemap = {}
		for _ in string.gmatch(content, "()\n") do
			table.insert(linemap, self.line)
			self.line += 1
		end
		table.insert(linemap, self.line)

		-- Count tailing newline
		if block.newline then
			self.line += 1
		end

		-- Push comment
		table.insert(self.segments, { comment_linemap = linemap, comment = content })
		return blockEndAt + 1
	end,
	--#endregion Blocked declare

	--#region Inline declare; deferred pushing for grouping
	{ "%-%-%-[\t ]*([^\n]+)(\n)", "%-%-%-[\t ]*([^\n]+)$" },
	function(self, str, pos, startAt, endAt, comment, newline)
		-- Process underline at inline declare starting
		if not self.inline_lastline then
			self:process_underline()
		end

		-- Clear whitespace, linebreaks between two inline
		table.clear(self.underline_buffer)
		table.clear(self.underline_linemap)

		-- Push deferred inline comment
		table.insert(self.inline_buffer, comment)

		-- Process newline
		if newline == "\n" then
			table.insert(self.inline_buffer, "\n")
			table.insert(self.inline_linemap, self.line)
			self.line += 1
		end

		-- Save lastline -- FIXME:
		self.inline_lastline = self.line
	end,
	process_deferred_inline = function(self)
		-- No deferred inline => skip
		local inline_lastline = self.inline_lastline
		if not inline_lastline then
			return
		end

		-- Push last line
		local inline_linemap = self.inline_linemap
		if inline_lastline ~= inline_linemap[#inline_linemap] then
			table.insert(inline_linemap, inline_lastline)
		end

		-- Push content
		table.insert(self.segments, {
			comment_linemap = inline_linemap,
			comment = table.concat(self.inline_buffer),
		})

		-- Clear deferred inline declare buffer
		self.inline_linemap = {}
		self.inline_buffer = {}
		self.inline_lastline = nil
	end,
	--#endregion Inline declare

	--#region Orphans
	-- Comment line; ignore
	"%-%-[^\n]*",
	parser.ignore, -- We dont need anything here
	-- Newline line and empty line; push as underline
	"([\t ]*\n)",
	function(self, str, pos, startAt, endAt, content)
		-- Push as under line; for parsing under type/function
		table.insert(self.underline_buffer, content)
		table.insert(self.underline_linemap, self.line)
		self.line += 1
		self.underline_lastline = self.line
	end,
	-- Lua string; push as underline and process deferred inline
	parser.luaStrings(function(self, str, pos, startAt, endAt, _str)
		-- Process deferred inline declare if possible
		self:process_deferred_inline()

		-- Push as underline
		local content = string.sub(str, startAt, endAt)
		table.insert(self.underline_buffer, content)

		-- Count lines
		for endpos in string.gmatch(content, "()\n") do
			table.insert(self.underline_linemap, self.line)
			self.line += 1
		end
		self.underline_lastline = self.line
	end),
	-- Push orphans as underline, process deferred inline
	orphans = function(self, under)
		-- Process deferred inline declare if possible
		self:process_deferred_inline()

		-- Push as underline
		table.insert(self.underline_buffer, under)
		self.underline_lastline = self.line
		-- orphans has no newline char, consumed by above tokens
	end,
	--#endregion Orphans

	--#region Underline push
	process_underline = function(self)
		-- self argument is not considered here;
		local underline_lastline = self.underline_lastline
		local comment = self.segments[#self.segments]
		if comment and underline_lastline then
			table.insert(self.underline_linemap, underline_lastline)
			comment.underline = table.concat(self.underline_buffer)
			comment.underline_linemap = self.underline_linemap
		end
		self.underline_buffer = {}
		self.underline_linemap = {}
		self.underline_lastline = nil
	end,
	--#endregion Underline push

	init = function(self)
		self.line = 1
		self.checkunder = false
		self.segments = {}

		self.inline_buffer = {}
		self.inline_linemap = {}
		self.inline_lastline = nil
		self.underline_buffer = {}
		self.underline_linemap = {}
		self.underline_lastline = nil
	end,
	stop = function(self)
		self:process_deferred_inline()
		self:process_underline()
		return self.segments
	end,
	noEOF = true,
})
export type moonwave_raw_linemap = { [number]: number }
export type moonwave_raw = {
	[number]: { comment: string, comment_linemap: { moonwave_raw_linemap }, underline: string, underline_linemap: { moonwave_raw_linemap } },
}
--#endregion raw

--#region underline parser, parse underline code content
-- local under = table.concat(self.underline_buffer)
-- local result, _ = self:under_func_parser(under)
-- if result.name then
-- 	self.comment[#self.comment].func = {
-- 		name = result.name,
-- 		method = result.method,
-- 	}
-- end
-- under_type_parser
local RESERVED_TYPE = 1
local RESERVED_FUNCTION = 2
local RESERVED_EXPORT = 3
local RESERVED_COLON = 4
local RESERVED_EQUAL = 5
local RESERVED_INDEX_OPEN = 6
local RESERVED_INDEX_CLOSE = 7
local RESERVED_LOCAL = 8
local EXPANSION_GENERIC = 15
local EXPANSION_NAME = 16
local EXPANSION_TYPE = 17
local EXPANSION_WHITESPACE = 18
local under_type_parser = parser.createParser({
	init = function(self, _str, pos, options)
		self.items = {}
	end,
	push_items = function(self, item)
		table.insert(self.items, item)
	end,
	push_whitespace = function(self, whitespace)
		if string.len(whitespace) == 0 then
			return
		end
		self:push_items({ type = EXPANSION_WHITESPACE, value = whitespace })
	end,
	stop = function(self)
		return self.items
	end,

	-- Type define starting with `export type` or `type`
	"%s*export(%s+)type",
	function(self, str, pos, startAt, endAt, name, whitespace)
		self:push_items({ type = RESERVED_EXPORT })
		self:push_whitespace(whitespace)
		self:push_items({ type = RESERVED_TYPE })
		self.define = true
	end,
	"%s*type",
	function(self, str, pos, startAt, endAt, name)
		self:push_items({ type = RESERVED_TYPE })
		self.define = true
	end,

	-- name
	"(%s*)([_%a][_%w]+)",
	function(self, str, pos, startAt, endAt, whitespace, name)
		if self.name then
			error("TRANSLATE_ME: 이름이 두번 연속 올 수 없음")
		end
		if not self.define then
			error("TRANSLATE_ME: 선언문이 오기 전에 이름이 올 수 없음")
		end
		self:push_whitespace(whitespace)
		self.name = name
		self:push_items({ type = EXPANSION_NAME, value = name })
	end,

	-- generic for type define
	"(%s*)<",
	function(self, str, pos, startAt, endAt, whitespaces)
		if not self.name then
			error("TRANSLATE_ME: 이름이 오기 전에 제네릭이 올 수 없음")
		end
		if self.generics then
			error("TRANSLATE_ME: 선행하는 제네릭이 이미 있음")
		end
		local generic = {}
		self.generics = generic
		type_parser.generic_parser.whitespace_parser(whitespaces, 1, generic)
		local _generic_names, genericEndAt = type_parser.generic_parser(str, endAt + 1, {
			isArgument = false,
			items = generic,
		})
		self:push_items({ type = EXPANSION_GENERIC, value = generic })
		return genericEndAt + 1
	end,
	"(%s*)=(%s*)",
	function(self, str, pos, startAt, endAt, whitespace_front, whitespace_back)
		if not self.name then
			error("TRANSLATE_ME: equal 은 이름 뒤에 올 수 있음")
		end
		self:push_whitespace(whitespace_front)
		self:push_items({ type = RESERVED_EQUAL })
		self:push_whitespace(whitespace_back)
		local parsed, parsedEndAt = type_parser(str, endAt + 1)
		self:push_items({ type = EXPANSION_TYPE, value = parsed })
		self.parsed = parsed
		return parsedEndAt + 1, true
	end,
	"()",
	function(self, str, pos, startAt, endAt)
		if self.define and not self.name then
			error("TRANSLATE_ME: 정의문 뒤에 이름이 오지 않음")
		elseif self.define then
			error("TRANSLATE_ME: 정의문 뒤에 타입 서술자가 오지 않음")
		end
		return pos, true
	end,
})
local under_func_parser = parser.createParser({
	init = function(self, _str, pos, options)
		self.items = {}
	end,
	push_items = function(self, item)
		table.insert(self.items, item)
	end,
	push_whitespace = function(self, whitespace)
		if string.len(whitespace) == 0 then
			return
		end
		self:push_items({ type = EXPANSION_WHITESPACE, value = whitespace })
	end,
	stop = function(self)
		return self.items
	end,

	return_parser = parser.createParser({
		"(%s*):(%s*)",
		function(self, str, pos, startAt, endAt, whitespace1, whitespace2)
			self.parent:push_whitespace(whitespace1)
			self.parent:push_items({ type = RESERVED_COLON })
			self.parent:push_whitespace(whitespace2)
			local parsed, parsedEndAt = type_parser(str, endAt + 1)
			self.parent:push_items({ type = EXPANSION_TYPE, value = parsed })
			return parsedEndAt + 1, true
		end,
		noEOF = true,
	}),

	argument_parser = parser.createParser({
		-- "%)",
	}),
})
-- local under_func_parser = parser.createParser({
-- 	colon_parser = parser.createParser({
-- 		":",
-- 		function(self, str, pos, startAt, endAt, name)
-- 			self.colon = true
-- 			table.insert(self.items, { type = RESERVED_COLON })
-- 		end,
-- 		init = function(self, str, pos, items)
-- 			self.items = items
-- 		end,
-- 	})

-- 	"^%s*local%s+([_%a][_%w]*)%s*=%s*function",
-- 	function(self, str, pos, startAt, endAt, name)
-- 		self.method = false
-- 		self.name = name
-- 		return endAt + 1, true
-- 	end,
-- 	{
-- 		"^%s*local%s+function%s+",
-- 		"^%s*function%s+",
-- 	},
-- 	function(self, str, pos, startAt, endAt)
-- 		local result, resultEndAt = self:function_parser(str, endAt + 1)
-- 		self.result = result
-- 		return resultEndAt + 1, true
-- 	end,
-- 	function_parser = parser.createParser({
-- 		"([_%a][_%w]*)",
-- 		function(self, str, pos, startAt, endAt, name)
-- 			if not self.indexed then
-- 				error(`{errline(self.parent.parent.line)} malformed function define`)
-- 			end
-- 			self.indexed = false
-- 			self.parent.name = name
-- 		end,
-- 		"%s+",
-- 		parser.ignore,
-- 		"%.",
-- 		function(self)
-- 			if self.parent.method then
-- 				error(`{errline(self.parent.parent.line)} malformed function define`)
-- 			end
-- 			self.indexed = true
-- 		end,
-- 		":",
-- 		function(self)
-- 			if self.parent.method then
-- 				error(`{errline(self.parent.parent.line)} malformed function define`)
-- 			end
-- 			self.parent.method = true
-- 			self.indexed = true
-- 		end,
-- 		"[%(<]",
-- 		parser.eof,
-- 		init = function(self)
-- 			self.indexed = true
-- 			self.parent.method = false
-- 		end,
-- 		stop = function(self)
-- 			if self.indexed then
-- 				error(`{errline(self.parent.parent.line)} malformed function define`)
-- 			end
-- 		end,
-- 		tailing = function() end,
-- 		orphans = function() end,
-- 	}),
-- 	noEOF = true,
-- })
-- export type T<> = ty
-- export type T = ty
-- type T<> = ty
-- type T = ty
-- under type parser <-- need concating
local under_field_parser = parser.createParser({
	init = function(self, _str, pos, options)
		self.items = {}
	end,
	push_items = function(self, item)
		table.insert(self.items, item)
	end,
	push_whitespace = function(self, whitespace)
		if string.len(whitespace) == 0 then
			return
		end
		self:push_items({ type = EXPANSION_WHITESPACE, value = whitespace })
	end,
	stop = function(self)
		return self.items
	end,

	"%s*([_%a][_%w]+)(%s*):(%s*)",
	function(self, str, pos, startAt, endAt, name, whitespace1, whitespace2)
		self.name = name
		self:push_items({ type = EXPANSION_NAME, value = name })
		self:push_whitespace(whitespace1)
		self:push_items({ type = RESERVED_COLON })
		self:push_whitespace(whitespace2)
		print(str, endAt + 1)
		local parsed, parsedEndAt = type_parser(str, endAt + 1)
		self:push_items({ type = EXPANSION_TYPE, value = parsed })
		return parsedEndAt + 1, true
	end,

	"%s*%[(%s*)",
	indexer = parser.createParser({
		"(%s*)%](%s*):(%s*)",
		function(self, str, pos, startAt, endAt, whitespace1, whitespace2, whitespace3)
			self.parent:push_whitespace(whitespace1)
			self.parent:push_items({ type = RESERVED_INDEX_CLOSE })
			self.parent:push_whitespace(whitespace2)
			self.parent:push_items({ type = RESERVED_COLON })
			self.parent:push_whitespace(whitespace3)
			return endAt + 1, true
		end,
	}),
	function(self, str, pos, startAt, endAt, whitespace)
		self:push_items({ type = RESERVED_INDEX_OPEN })
		self:push_whitespace(whitespace)
		local idxParsed, idxParsedEndAt = type_parser(str, endAt + 1)
		self:push_items({ type = EXPANSION_TYPE, value = idxParsed })
		local _, closedAt = self:indexer(str, idxParsedEndAt + 1)
		local typeParsed, typeParedEndAt = type_parser(str, closedAt + 1)
		self:push_items({ type = RESERVED_TYPE, value = typeParsed })
		return typeParedEndAt + 1, true
	end,
	noEOF = true,
})
print(under_type_parser([[
	export type qwreey<G> = {G}
]]))
print(under_field_parser([[
	wow: Take<true...>
]]))
-- TODO: not impl just yet
print(under_func_parser([[
	local function wow(f: number): Ret<true>
]]))

--#endregion underline parser

--#region low, blocks to element (tag, comment)
-- Parse @tag and comment. one --[=[]=] => one element
local LOW_ITEM_COMMENT = 0
local LOW_ITEM_TAG = 1
local moonwave_low_parser = parser.createParser({
	"\n",
	function(self)
		self.line += 1
		table.insert(self.comment, "\n")
	end,

	-- Process escape
	"(\\.)",
	function(self, str, pos, startAt, endAt, char)
		table.insert(self.comment, char)
	end,

	-- Code block, should be 'comments' content. ignore tagged annotations
	"```",
	codeInner = parser.createParser({
		"```",
		parser.eof,
		"\n",
		function(self)
			table.insert(self.parent.comment, "\n")
			self.parent.line += 1
		end,
		orphans = function(self, str)
			table.insert(self.parent.comment, str)
		end,
		stop = function(self)
			table.insert(self.parent.comment, "```")
		end,
	}),
	function(self, str, pos, startAt, endAt)
		table.insert(self.comment, "```")
		local _, codeEndAt = self:codeInner(str, endAt + 1)
		return codeEndAt + 1
	end,

	-- Inline codes, should be 'comments' content. ignore tagged annotations
	"`",
	inlineInner = parser.createParser({
		-- Process escape
		"(\\.)",
		function(self, str, pos, startAt, endAt, char)
			table.insert(self.parent.comment, char)
		end,
		"\n",
		function(self)
			table.insert(self.parent.comment, "\n")
			self.parent.line += 1
		end,
		"`",
		parser.eof,
		orphans = function(self, str)
			table.insert(self.parent.comment, str)
		end,
		stop = function(self)
			table.insert(self.parent.comment, "`")
		end,
	}),
	function(self, str, pos, startAt, endAt)
		table.insert(self.comment, "`")
		local _, codeEndAt = self:inlineInner(str, endAt + 1)
		return codeEndAt + 1
	end,

	-- Tagged annotations, with arguments
	{ "@(%a+) +([^\n]+\n)", "@(%a+) +([^\n]+)$" },
	function(self, str, pos, startAt, endAt, name, value)
		self:push_item({ name = name, value = value, line = self.linemaps[self.line] })
		self.line += 1
	end,

	-- Tagged annotations, without arguments
	{ "@(%a+)([\n \t])", "@(%a+)$" },
	function(self, str, pos, startAt, endAt, name, tailing)
		self:push_item({ name = name, line = self.linemaps[self.line] })
		if tailing == "\n" then
			self.line += 1
		end
	end,

	push_item = function(self, item)
		if #self.comment ~= 0 then
			table.insert(self.items, {
				value = stripWhitespaces(table.concat(self.comment)),
				type = LOW_ITEM_COMMENT,
			})
		end
		self.comment = {}
		if item then
			item.type = LOW_ITEM_TAG
			table.insert(self.items, item)
		end
	end,
	orphans = function(self, str)
		table.insert(self.comment, str)
	end,
	tailing = function(self, str)
		table.insert(self.comment, str)
	end,
	init = function(self, _str, _pos, linemaps)
		self.comment = {}
		self.line = 1
		self.linemaps = linemaps
		self.items = {}
	end,
	stop = function(self)
		self:push_item()
		return {
			items = self.items,
			first_line = self.linemaps[1],
			end_line = self.linemaps[self.line - 1],
		}
	end,
	noEOF = true,
})
export type moonwave_low_comment = {
	type: number,
	value: string,
}
export type moonwave_low_tag = {
	type: number,
	value: string?,
	name: string,
	line: number,
}
export type moonwave_low_element = {
	first_line: number,
	end_line: number,
	items: { moonwave_low_comment & moonwave_low_tag },
	type: any,
}
export type moonwave_low = { [number]: moonwave_low_element }
local function moonwave_low(segments: moonwave_raw): moonwave_low
	local low = table.create(#segments) :: moonwave_low
	for index, raw in ipairs(segments) do
		local element = moonwave_low_parser(raw.comment, 1, raw.comment_linemap)
		element.func = raw.func
		low[index] = element
	end
	return low
end
local function moonwave_low_tag_find(tags: moonwave_low_tag_list, tag_name: string): moonwave_low_tag?
	for _, tag in ipairs(tags) do
		if tag.name == tag_name then
			return tag
		end
	end
	return nil
end
--#endregion low

--#region middle, gather elements by within, specific element kind
export type moonwave_middle_kind = "method" | "class" | "function" | "interface" | "prop" | "field" | "type" | "unknown"
local moonwave_middle_kind_lookup = {
	"class",
	"method",
	"function",
	"interface",
	"prop",
	"field",
	"type",
}
local moonwave_commentable_tags = {
	param = true,
	["return"] = true,
	error = true,
}
export type moonwave_middle_tag = {
	value: string?,
	name: string,
	line: number,
	comment: string?,
}
export type moonwave_middle_tag_list = { [number]: moonwave_middle_tag }
export type moonwave_middle_element = {
	kind: moonwave_middle_kind,
	within: string | ":ungrouped",
	comment: string,
	name: string?,
	tags: moonwave_middle_tag_list,
	line: number,
}
export type moonwave_middle = {
	-- group with within
	[string]: {
		-- class it self
		self: moonwave_middle_element,
		[number]: moonwave_middle_element,
	},
	[":ungrouped"]: { [number]: moonwave_middle_element },
}
local function moonwave_middle_get_kind(element: moonwave_low_element): (moonwave_middle_kind, string)
	local tags = element.items
	for _, kind in ipairs(moonwave_middle_kind_lookup) do
		local tag = moonwave_low_tag_find(tags, kind)
		if tag then
			return kind, stripWhitespaces(tag.value)
		end
	end
	local func = element.func
	if func then
		return if func.method then "method" else "function", func.name
	end
	return "unknown", nil
end
local function moonwave_middle_push(middle: moonwave_middle, element: moonwave_middle_element)
	local within = middle[element.within]
	if not within then
		within = {}
		middle[element.within] = within
	end
	if element.kind == "class" then
		if within.self then
			error(`@class {element.within} already defined`)
		end
		within.self = element
	else
		table.insert(within, element)
	end
end
local function moonwave_middle(low: moonwave_low): moonwave_middle
	local middle = {} :: moonwave_middle
	for _, element in ipairs(low) do
		local items = element.items
		local kind, name = moonwave_middle_get_kind(element)
		local within = moonwave_low_tag_find(items, "within")
		local tags = {}
		local result = {
			name = name,
			within = if kind == "class"
				then name
				else (if within then stripWhitespaces(within.value) else ":ungrouped"),
			tags = tags,
			kind = kind,
			line = element.first_line,
			comment = "",
		}
		local commentTarget = result
		for _, item in ipairs(items) do
			if item.type == LOW_ITEM_COMMENT then
				if not commentTarget.comment then
					commentTarget.comment = ""
				end
				commentTarget.comment ..= item.value
			else
				local tag = {
					name = item.name,
					line = item.line,
					value = item.value,
				}
				table.insert(tags, tag)
				commentTarget =
					if moonwave_commentable_tags[item.name]
					then tag
					else result
			end
		end
		moonwave_middle_push(middle, result)
	end
	return middle
end
--#endregion middle

--#region high, handle all moonwave tags and export classes
export type moonwave_high_kind = moonwave_middle_kind
export type moonwave_high_base = {
	kind: moonwave_high_kind,
	line: number,
	within: string,
	name: string,
	comment: string,
	tags: { [number]: string }?,
	unused_tags: moonwave_middle_tag_list?,
	raw_tags: moonwave_middle_tag_list,
}
export type moonwave_high_usage = {
	unreleased: boolean,
	since: string?,
	deprecated: { version: string, description: string }?,
}
export type moonwave_high_realm = {
	server: boolean,
	client: boolean,
	plugin: boolean,
}
export type moonwave_high_visibility = {
	private: boolean,
	ignore: boolean,
}
export type moonwave_high_field = {
	readonly: boolean,

	type: string?,

	types: { [number]: moonwave_high_type }?,
} & moonwave_high_base & moonwave_high_usage & moonwave_high_realm & moonwave_high_visibility
export type moonwave_high_type = {
	type: string,
	name: string,
	line: number,
}
export type moonwave_high_unknown = {
	kind: "unknown",
	line: number,
	within: string,
	comment: string,
	raw_tags: moonwave_middle_tag_list,
}
export type moonwave_high_function_param = { name: string, type: string?, description: string?, line: number, comment: string? }
export type moonwave_high_function_return = { type: string, description: string?, line: number, comment: string? }
export type moonwave_high_function_error = { type: string, description: string?, line: number, comment: string? }
export type moonwave_high_function = {
	yields: boolean,

	-- <name> -- [desc]
	-- <name> [desc]
	-- `<name>` [desc]
	-- `<name>` -- [desc]
	params: { [number]: moonwave_high_function_param }?,

	-- <type> -- [desc]
	-- <type> [desc]
	-- `<type>` [desc]
	-- `<type>` -- [desc]
	returns: { [number]: moonwave_high_function_return }?,

	-- <type> -- [desc]
	-- <type> [desc]
	-- `<type>` [desc]
	-- `<type>` -- [desc]
	errors: { [number]: moonwave_high_function_error }?,

	types: { [number]: moonwave_high_type }?,
} & moonwave_high_base & moonwave_high_usage & moonwave_high_realm & moonwave_high_visibility
export type moonwave_high_class = {
	interfaces: { [number]: moonwave_high_interface }?,
	methods: { [number]: moonwave_high_function }?,
	functions: { [number]: moonwave_high_function }?,
	fields: { [number]: moonwave_high_field }?,
	props: { [number]: moonwave_high_field }?,
	unknowns: { [number]: moonwave_high_unknown }?,
	types: { [number]: moonwave_high_type }?,
} & moonwave_high_base & moonwave_high_usage & moonwave_high_realm & moonwave_high_visibility
export type moonwave_high = { [string]: moonwave_high_class, [":ungrouped"]: moonwave_high_class }
export type moonwave_high_item =
	moonwave_high_interface
	| moonwave_high_function
	| moonwave_high_field
	| moonwave_high_unknown

local function moonwave_high_list_push(moonwave_class_list: moonwave_high, item: moonwave_high_item)
	local kind = (item :: moonwave_high_base).kind
	local within = (item :: moonwave_high_base).within
	local class = moonwave_class_list[within]

	if not class then
		class = {}
		moonwave_class_list[within] = class
	end

	if kind == "class" then
		for key, value in pairs(item :: moonwave_high_class) do
			class[key] = value
		end
		return
	end

	local list = class[kind .. "s"]
	if not list then
		list = {}
		class[kind .. "s"] = list
	end

	table.insert(list, item)
end
local function parse_dashed_value(dashed_value: string, line: number): (string?, string?, boolean?)
	local head, body = string.match(dashed_value, "^(.-)[\t ]+%-%-[\t ]+(.+)$")
	if head then
		return head, body, true
	end

	-- with ""
	local first_char = string.sub(dashed_value, 1, 1)
	if first_char == "[" or first_char == "'" or first_char == '"' then
		local passed, err, endAt = pcall(parser.luaStringParser(dashed_value))
		if not passed then
			error(`{errline(line)} lua string parsing failed. {err}`)
		end
		return string.sub(dashed_value, 1, endAt), stripWhitespaces(string.sub(dashed_value, endAt + 1, -1)), true
	end

	head, body = string.match(dashed_value, "^([^ \t]+) +(.+)$")
	if head then
		return head, body, false
	end
	return nil, nil, nil
end
-- handle tag tag
local function moonwave_high_handle_base(item: moonwave_high_base, tag: moonwave_middle_tag): boolean
	if tag.name == "tag" then
		table.insert(getOrCreateTable(item, "tags"), tag.value)
		return true
	end

	return false
end
-- handle unreleased, deprecated, since tag
local function moonwave_high_handle_usage(item: moonwave_high_usage, tag: moonwave_middle_tag?): boolean
	-- default value
	if not tag then
		item.unreleased = false
		return false
	end

	-- unreleased
	if tag.name == "unreleased" then
		item.unreleased = true
		return true
	end

	-- deprecated
	if tag.name == "deprecated" then
		if item.deprecated then
			item.deprecated.body = `{item.deprecated.body}\n{tag.value}`
		else
			local head, body = parse_dashed_value(tag.value, tag.line)
			item.deprecated = {
				head = head or "",
				body = body or tag.value,
			}
		end
		return true
	end

	-- since
	if tag.name == "since" then
		setOrConcatString(item, "since", tag.value)
		return true
	end

	return false
end
-- handle client, server, plugin tag
local function moonwave_high_handle_realm(item: moonwave_high_realm, tag: moonwave_middle_tag?): boolean
	-- default value
	if not tag then
		item.client = false
		item.server = false
		item.plugin = false
		return false
	end

	if tag.name == "server" then
		item.server = true
		return true
	elseif tag.name == "client" then
		item.client = true
		return true
	elseif tag.name == "plugin" then
		item.plugin = true
		return true
	end

	return false
end
-- handle ignore, private tag
local function moonwave_high_handle_visibility(item: moonwave_high_visibility, tag: moonwave_middle_tag?): boolean
	-- default
	if not tag then
		item.ignore = false
		item.private = false
		return false
	end

	if tag.name == "private" then
		item.private = true
		return true
	elseif tag.name == "ignore" then
		item.ignore = true
		return true
	end

	return false
end
-- handle readonly tag
local function moonwave_high_handle_field(item: moonwave_high_field, tag: moonwave_middle_tag?): boolean
	if not tag then
		item.readonly = false
		local name, type_ = string.match(item.name, "^([^ \t]+)[ \t]+(.+)$")
		if name then
			item.name = name
			item.type = type_
		end
		return false
	end

	if tag.name == "readonly" then
		item.readonly = true
		return true
	end

	return false
end
-- handle yields, param, return, error tag
local function moonwave_high_handle_function(item: moonwave_high_function, tag: moonwave_middle_tag?): boolean
	-- default
	if not tag then
		item.yields = false
		return false
	end

	if tag.name == "yields" then
		item.yields = true
		return true
	end

	if tag.name == "param" then
		local name, tailing = string.match(tag.value, "^([^ \t]+)[\t ]+(.+)$")
		if not name then
			error(`{errline(tag.line)} unexpect param content: {tag.value}`)
		end
		local head, body, dashed = parse_dashed_value(tailing, tag.line)
		local param = {
			name = name,
			line = tag.line,
			comment = tag.comment,
		} :: moonwave_high_function_param
		if head and dashed then
			param.type = head
			param.description = body
		elseif tailing ~= "" then
			param.description = tailing
		end
		table.insert(getOrCreateTable(item, "params"), param)
		return true
	end

	if tag.name == "return" then
		local return_ = {
			line = tag.line,
			comment = tag.comment,
		} :: moonwave_high_function_return
		local head, body, dashed = parse_dashed_value(tag.value, tag.line)
		if head and dashed then
			return_.type = head
			return_.description = body
		else
			if tag.value == "" then
				error(`{errline(tag.line)} missing content on reutrn`)
			end
			return_.description = tag.value
		end
		table.insert(getOrCreateTable(item, "returns"), return_)
		return true
	end

	if tag.name == "error" then
		local head, body = parse_dashed_value(tag.value, tag.line)
		local error_ = {
			line = tag.line,
			comment = tag.comment,
		} :: moonwave_high_function_error
		if head then
			error_.type = head
			error_.description = body
		else
			if tag.value == "" then
				error(`{errline(tag.line)} missing content on error`)
			end
			error_.type = tag.value
		end
		table.insert(getOrCreateTable(item, "errors"), error_)
		return true
	end

	return false
end
-- handle type tag
local function moonwave_high_handle_type(
	item: {
		types: { [number]: moonwave_high_type }?,
	},
	tag: moonwave_middle_tag
): boolean
	if tag.name == "type" then
		local name, type_ = string.match(tag.value, "^([^ \t]+)[ \t]+$")
		if not name then
			error(`{errline(tag.line)} missing content on type`)
		end
		table.insert(
			getOrCreateTable(item, "types"),
			{ name = name, type = type_, line = tag.line } :: moonwave_high_type
		)
		return true
	end

	return false
end
-- handle middle element (to high item)
local function moonwave_high_handle_element(element: moonwave_middle_element): moonwave_high_item
	local base = {
		comment = element.comment,
		within = element.within,
		name = element.name,
		kind = element.kind,
		raw_tags = element.tags,
		line = element.line,
	} :: moonwave_high_base | moonwave_high_unknown

	local kind = element.kind :: moonwave_middle_kind
	if kind == "unknown" then
		return base
	end

	local isField = kind == "prop" or kind == "field"
	local isFunction = (kind == "function" or kind == "method")
	local isInterface = kind == "interface"
	local isClass = kind == "class"
	local hasTypes = isField or isFunction or isInterface or isClass

	moonwave_high_handle_usage(base :: moonwave_high_usage)
	moonwave_high_handle_realm(base :: moonwave_high_realm)
	moonwave_high_handle_visibility(base :: moonwave_high_visibility)
	if isField then
		moonwave_high_handle_field(base :: moonwave_high_field)
	end
	if isFunction then
		moonwave_high_handle_function(base :: moonwave_high_field)
	end

	local unused_tags = {}
	for _, tag in ipairs(element.tags) do
		if
			kind ~= "unknown"
			and (
				moonwave_high_handle_base(base :: moonwave_high_base, tag)
				or moonwave_high_handle_usage(base :: moonwave_high_usage, tag)
				or moonwave_high_handle_realm(base :: moonwave_high_realm, tag)
				or moonwave_high_handle_visibility(base :: moonwave_high_visibility, tag)
			)
		then
		elseif isField and moonwave_high_handle_field(base :: moonwave_high_field, tag) then
		elseif isFunction and moonwave_high_handle_function(base :: moonwave_high_function, tag) then
		elseif hasTypes and moonwave_high_handle_type(base :: any, tag) then
		elseif
			tag.name == "within"
			or tag.name == "class"
			or tag.name == "method"
			or tag.name == "function"
			or tag.name == "interface"
			or tag.name == "prop"
			or tag.name == "field"
			or tag.name == "type"
		then
		else
			-- unprocessed tag
			table.insert(unused_tags, tag)
		end
	end

	if #unused_tags ~= 0 then
		base.unused_tags = unused_tags
	end

	return base
end
local function moonwave_high(middle: moonwave_middle): moonwave_high
	local high = { [":ungrouped"] = {} } :: moonwave_high

	for _, items in pairs(middle) do
		if items.self then
			moonwave_high_list_push(high, moonwave_high_handle_element(items.self))
		end
		for _, item in ipairs(items) do
			moonwave_high_list_push(high, moonwave_high_handle_element(item))
		end
	end

	return high
end
--#endregion high

--#region docgen, compat with lune docgen
local docgen = {}
docgen.__index = docgen

function docgen.new()
	return setmetatable({ "<!-- markdownlint-disable -->\n\n" }, docgen)
end

function docgen:push(str: string): docgen
	table.insert(self, str)
	return self
end

function docgen:finalize(): string
	return string.gsub(table.concat(self), "\n+$", "") .. "\n"
end

function docgen:pushTitle(str: string, level: number?): docgen
	self:push(`{string.rep("#", level or 1)} {str}\n\n`)
	return self
end

function docgen:pushHr(): docgen
	self:push("\n---\n\n")
	return self
end

function docgen.inline(str: string): string
	return `\`{string.gsub(str, "`", "\\`")}\``
end

function docgen.strip(str: string): string
	return string.gsub(string.gsub(str, "^\n+", ""), "\n+$", "")
end

function docgen.indent(str: string, indent: string): string
	return `{indent}{string.gsub(str, "\n", `\n{indent}`)}`
end

function docgen:pushAttrs(item: moonwave_high_field | moonwave_high_function | moonwave_high_class): docgen
	local pushed = false

	-- unreleased tag
	if item.unreleased then
		self:push("**@unreleased**\n")
		pushed = true
	end

	-- readonly tag
	if (item :: moonwave_high_field).readonly then
		self:push("**@readonly**\n")
		pushed = true
	end

	-- since tag
	local since = item.since
	if since then
		self:push(`**@since** {docgen.strip(since)}\n`)
		pushed = true
	end

	-- deprecated
	local deprecated = item.deprecated
	if deprecated then
		self:push(
			`**@deprecated** {docgen.inline(docgen.strip(deprecated.version))} {docgen.strip(deprecated.description)}\n`
		)
		pushed = true
	end

	if item.tags then
		for _, tag in item.tags do
			if tag == "must_use\n" then
				self:push("**@must_use**\n")
				pushed = true
				break
			end
		end
	end
	if item.unused_tags then
		for _, tag in item.unused_tags do
			if tag.name == "muse_use" then
				self:push("**@must_use**\n")
				pushed = true
				break
			end
		end
	end

	if pushed then
		self:push("\n")
	end

	return self
end

-- Push properties
function docgen:pushProps(props: { moonwave_high_field }, _titleIndent: number?, noTitle: boolean?): docgen
	if #props == 0 then
		return
	end
	local titleIndent = _titleIndent or 2
	if not noTitle then
		self:pushTitle("Properties", titleIndent)
	end
	for index, item in props do
		if item.ignore then
			continue
		end

		-- name
		self:pushTitle(docgen.strip(item.name), titleIndent + 1)

		-- attrs
		self:pushAttrs(item)

		-- inline type
		if item.type then
			self:push(`{docgen.inline(docgen.strip(item.type))}\n\n`)
		end

		-- comment
		if item.comment ~= "" then
			self:push(`{docgen.strip(item.comment)}\n`)
		end

		-- hr
		if props[index + 1] then
			self:pushHr()
		end
	end
	self:push("\n")
	return self
end

function docgen:pushFields(fields: { moonwave_high_field }, titleIndent: number?, noTitle: boolean?): docgen
	if #fields == 0 then
		return
	end
	if not noTitle then
		self:pushTitle("Fields", titleIndent or 2)
	end
	self:pushProps(fields, titleIndent, true)
	return self
end

function docgen:pushFunctions(functions: { moonwave_high_function }, _titleIndent: number?, noTitle: boolean?): docgen
	if #functions == 0 then
		return
	end
	local titleIndent = _titleIndent or 2
	if not noTitle then
		self:pushTitle("Functions", titleIndent)
	end
	for index, item in functions do
		if item.ignore then
			continue
		end

		-- name
		self:pushTitle(docgen.strip(item.name), titleIndent + 1)

		-- attrs
		self:pushAttrs(item)

		-- comment
		if item.comment ~= "" then
			self:push(`{docgen.strip(item.comment)}\n\n`)
		end

		-- params
		if item.params then
			self:pushTitle("Parameters", titleIndent + 2)
			for _, param in item.params do
				if param.type then
					self:push(
						`- **{docgen.strip(param.name)}** {docgen.inline(docgen.strip(param.type))} {docgen.strip(
							param.description
						)}\n`
					)
				else
					self:push(`- {docgen.inline(docgen.strip(param.name))} {docgen.strip(param.description)}\n`)
				end
			end
			if item.returns then
				self:push("\n")
			end
		end

		-- returns
		if item.returns then
			self:pushTitle("Returns", titleIndent + 2)
			for _, return_ in item.returns do
				if return_.type then
					self:push(`- {docgen.inline(docgen.strip(return_.type))} {docgen.strip(return_.description)}\n`)
				else
					self:push(`- {docgen.strip(return_.description)}\n`)
				end
			end
		end

		-- errors
		if item.errors then
			self:pushTitle("Errors", titleIndent + 2)
			for _, error_ in item.errors do
				if error_.type then
					self:push(`- {docgen.inline(docgen.strip(error_.type))} {docgen.strip(error_.description)}\n`)
				else
					self:push(`- {docgen.strip(error_.description)}\n`)
				end
			end
		end

		-- hr
		if functions[index + 1] then
			self:pushHr()
		end
	end
	self:push("\n")
	return self
end

function docgen:pushMethods(methods: { moonwave_high_function }, titleIndent: number?, noTitle: boolean?): docgen
	if #methods == 0 then
		return
	end
	if not noTitle then
		self:pushTitle("Methods", titleIndent or 2)
	end
	self:pushFunctions(methods, titleIndent, true)
	return self
end

function docgen.filterConstructor(
	methods: { moonwave_high_function }
): ({ moonwave_high_function }, { moonwave_high_function }?)
	local filtered = {}
	local constructors = {}

	for _, method in methods do
		if (method.tags and table.find(method.tags, "Constructor")) or method.name == "new" then
			table.insert(constructors, method)
			continue
		end
		table.insert(filtered, method)
	end

	return filtered, if #constructors == 0 then nil else constructors
end

function docgen:pushClass(class: moonwave_high_class, _titleIndent: number?): docgen
	local titleIndent = _titleIndent or 1
	local childrenIndent = titleIndent + 1
	self:pushTitle(class.name, titleIndent)

	-- attrs
	self:pushAttrs(class)

	-- Filter constructors
	local functions: { moonwave_high_function }?
	local functionConstructors: { moonwave_high_function }?
	local methods: { moonwave_high_function }?
	local methodConstructors: { moonwave_high_function }?
	if class.functions then
		functions, functionConstructors = docgen.filterConstructor(class.functions)
	end
	if class.methods then
		methods, methodConstructors = docgen.filterConstructor(class.methods)
	end

	-- Push comment
	if class.comment ~= "" then
		self:pushComment(class.comment)
	end

	-- Push constructors
	if functionConstructors or methodConstructors then
		self:pushTitle("Constructors", childrenIndent)
		if functionConstructors then
			self:pushFunctions(functionConstructors, childrenIndent, false)
		end
		if methodConstructors then
			self:pushFunctions(methodConstructors, childrenIndent, false)
		end
	end

	-- Children
	if class.fields then
		self:pushFields(class.fields, childrenIndent)
	end
	if class.props then
		self:pushProps(class.props, childrenIndent)
	end
	if functions then
		self:pushFunctions(functions, childrenIndent)
	end
	if methods then
		self:pushMethods(methods, childrenIndent)
	end
	-- TODO: type

	return self
end

function docgen:pushComment(comment: string): docgen
	self:push(`{docgen.strip(comment)}\n\n`)
	return self
end

export type docgenSimpleFieldOptions = { withoutType: boolean?, withoutCommentLinebreak: boolean? }
function docgen:pushSimpleField(fields: { moonwave_high_field }, options: docgenSimpleFieldOptions?): docgen
	local withType = options and options.withType
	local withoutCommentLinebreak = options and options.withoutCommentLinebreak
	for _, field in fields do
		local comment = if field.comment == ""
			then ""
			else `{if withoutCommentLinebreak then " " else "\n\n"}{docgen.indent(
				docgen.strip(field.comment),
				"  "
			)}{if withoutCommentLinebreak then "" else "\n"}`
		if withType then
			self:push(`- **{docgen.strip(field.name)}** {docgen.inline(docgen.strip(field.type))}{comment}\n`)
		else
			self:push(`- {docgen.inline(docgen.strip(field.name))}{comment}\n`)
		end
	end
	return self
end

export type docgen = {
	new: () -> docgen,
	push: (self: docgen, str: string) -> docgen,
	finalize: (self: docgen) -> string,
	pushTitle: (self: docgen, str: string, level: number?) -> docgen,
	inline: (str: string) -> string,
	strip: (str: string) -> string,
	indent: (str: string, indent: string) -> string,
	pushHr: (self: docgen) -> docgen,
	pushSimpleField: (fields: { moonwave_high_field }, options: docgenSimpleFieldOptions?) -> docgen,
	pushProps: (
		self: docgen,
		props: { moonwave_high_field },
		titleIndent: number?,
		noTitle: boolean?
	) -> docgen,
	pushFields: (
		self: docgen,
		fields: { moonwave_high_field },
		titleIndent: number?,
		noTitle: boolean?
	) -> docgen,
	pushFunctions: (
		self: docgen,
		functions: { moonwave_high_function },
		titleIndent: number?,
		noTitle: boolean?
	) -> docgen,
	pushMethods: (
		self: docgen,
		methods: { moonwave_high_function },
		titleIndent: number?,
		noTitle: boolean?
	) -> docgen,
	pushAttrs: (self: docgen, item: moonwave_high_field | moonwave_high_function | moonwave_high_class) -> docgen,
	pushClass: (self: docgen, class: moonwave_high_class, titleIndent: number?) -> docgen,
	filterConstructor: (
		methods: { moonwave_high_function }
	) -> ({ moonwave_high_function }, { moonwave_high_function }?),
	pushComment: (self: docgen, comment: string) -> docgen,
}
--#endregion docgen, compat with lune docgen

local function parseString(content: string): moonwave_high
	local raw = moonwave_raw(content)
	local low = moonwave_low(raw)
	local middle = moonwave_middle(low)
	local high = moonwave_high(middle)
	return high
end

return {
	docgen = docgen,
	parseString = parseString,
	moonwave_high = moonwave_high,
	moonwave_middle = moonwave_middle,
	moonwave_low = moonwave_low,
	moonwave_raw = moonwave_raw :: any,
} :: {
	parseString: (content: string) -> moonwave_high,
	docgen: docgen,
	moonwave_raw: (content: string, startAt: number?) -> { [number]: { comment: string, linenums: { number } } },
	moonwave_low: (raw: moonwave_raw) -> moonwave_low,
	moonwave_middle: (low: moonwave_low) -> moonwave_middle,
	moonwave_high: (middle: moonwave_middle) -> moonwave_high,
}
