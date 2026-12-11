-- course-notes: adds a "WWU courses" note near the end of a notes page
-- (HTML output only, not revealjs).
--
-- The note lists the courses whose topics link to this page's topics in a
-- course-connections data file, such as data/course-connections.yml of
-- Morrison-Lab/csci201, so no page carries a copy of the course lists.
-- The file is read at render time and cached in .quarto/course-notes/.
--
-- A page matches each topic whose `url` is the page's published address:
-- the `site-url` setting plus the page's path with .qmd replaced by .html,
-- with an optional #section. A page that no topic names gets no note.
--
-- Settings, in the project or page metadata (only `site-url` is required):
--
--   course-notes:
--     site-url: "https://morrison-lab.github.io/mcs/"
--     data: "<URL of the course-connections YAML>"
--     max-age: 3600          # seconds a fetched copy is reused
--     title: "WWU courses"   # the callout's title
--     map: "<URL of the topic-by-topic page>"
--     map-title: "Where CSCI 201 Fits"
--
-- The data file needs `topics` (id, course, url), `courses` (id, code, and
-- role: "this" for the course the notes serve, which the note leaves out),
-- `links` (from, to: a topic id or a list of them) and `banner_term`, the
-- WWU Banner term each course's catalog link is built for.

local DATA_URL = "https://raw.githubusercontent.com/Morrison-Lab/csci201/main/data/course-connections.yml"
local MAP_URL = "https://morrison-lab.github.io/csci201/chapters/course-connections.html"
local MAP_TITLE = "Where CSCI 201 Fits"
local TITLE = "WWU courses"
local MAX_AGE = 3600
local BANNER = "https://web4u.banner.wwu.edu/pls/wwis/bwckctlg.p_disp_course_detail"
  .. "?cat_term_in=%s&subj_code_in=%s&crse_numb_in=%s"

local str = pandoc.utils.stringify

local function warn(message)
  io.stderr:write("course-notes: " .. message .. "; no note added\n")
end

-- A metadata value as a string, or the default when it is unset.
local function setting(opts, key, default)
  if type(opts) ~= "table" or opts[key] == nil then return default end
  return str(opts[key])
end

-- A YAML value that is a scalar or a list of scalars, as a Lua list of strings.
local function as_list(v)
  if v == nil then return {} end
  if pandoc.utils.type(v) == "List" then
    local out = {}
    for _, x in ipairs(v) do out[#out + 1] = str(x) end
    return out
  end
  return { str(v) }
end

local function read_file(file)
  local f = io.open(file, "r")
  if not f then return nil end
  local text = f:read("a")
  f:close()
  return text
end

-- Write through a temporary file and rename it, so a render stopped mid-write
-- never leaves a truncated copy behind.
local function write_file(file, text)
  local tmp = file .. ".tmp"
  local f = io.open(tmp, "w")
  if not f then return end
  f:write(text)
  f:close()
  -- On Windows a rename onto an existing file fails, so remove it first.
  if not os.rename(tmp, file) then
    os.remove(file)
    os.rename(tmp, file)
  end
end

-- The data file's text as metadata. The file is YAML, so it is read as a
-- markdown metadata block; `-smart` keeps "--" in a URL from becoming a dash.
local function parse(text)
  text = text:gsub("^%s*%-%-%-[ \t]*\n", "")
  local ok, doc = pcall(pandoc.read, "---\n" .. text .. "\n---\n", "markdown-smart")
  if not ok then return nil end
  local meta = doc.meta
  -- Anything else, such as the body of a 404 page, is not the data file.
  if not meta.topics or not meta.courses then return nil end
  return meta
end

-- Seconds a failed fetch waits before the next page tries again: long enough
-- that one render does not wait on the network for every page, short enough
-- that a passing outage does not last for `max_age`.
local RETRY = 60

-- The data, fetched at most once per `max_age` seconds.
-- The cache is named by a hash of the URL, so a changed URL never reads
-- another URL's copy. Its stamp file holds the time of the next fetch:
-- `max_age` after a success, RETRY after a failure. Only a fetched file that
-- parses as the data replaces the cache; otherwise a cached copy of any age
-- is used.
local function load(url, max_age)
  local root = quarto and quarto.project and quarto.project.directory
  local dir = root and pandoc.path.join({ root, ".quarto", "course-notes" })
  local key = pandoc.utils.sha1(url)
  local cache = dir and pandoc.path.join({ dir, key .. ".yml" })
  local stamp_file = dir and pandoc.path.join({ dir, key .. ".next" })
  local text = cache and read_file(cache)
  local meta = text and parse(text)
  local next_fetch = stamp_file and tonumber(read_file(stamp_file) or "")
  if next_fetch and os.time() < next_fetch then return meta end
  -- pandoc returns an HTTP error page's body without raising, so the body
  -- is checked by `parse` before it is trusted.
  local ok, _, contents = pcall(pandoc.mediabag.fetch, url)
  local fetched = ok and contents and parse(contents)
  if dir then pandoc.system.make_directory(dir, true) end
  if fetched then
    if cache then write_file(cache, contents) end
    if stamp_file then write_file(stamp_file, tostring(os.time() + max_age)) end
    return fetched
  end
  io.stderr:write("course-notes: could not fetch the data from " .. url
    .. (meta and "; using the cached copy\n" or "\n"))
  if stamp_file then write_file(stamp_file, tostring(os.time() + RETRY)) end
  return meta
end

-- This page's published address, from `site-url` and the page's path.
local function page_url(site)
  local root = quarto and quarto.project and quarto.project.directory
  -- Quarto hands pandoc a temporary file, so ask Quarto for the page's own path.
  local input = quarto and quarto.doc and quarto.doc.input_file
  if not root or not input then return nil end
  local rel = pandoc.path.make_relative(input, root):gsub("\\", "/"):gsub("%.qmd$", ".html")
  return site:gsub("/?$", "/") .. rel
end

local function course_link(course, term)
  local code = str(course.code)
  local subj, num = code:match("^(%u+) (%d%d%d)$")
  if not subj or term == "" then return pandoc.Str(code) end
  return pandoc.Link(code, string.format(BANNER, term, subj, num))
end

-- The courses on the other end of links that touch the page's topics, in
-- data order, leaving out the course the notes serve (role "this").
local function related_courses(meta, mine)
  local by_topic, by_course, this = {}, {}, {}
  for _, t in ipairs(meta.topics) do
    if t.id then by_topic[str(t.id)] = t end
  end
  for _, c in ipairs(meta.courses) do
    by_course[str(c.id)] = c
    if c.role and str(c.role) == "this" then this[str(c.id)] = true end
  end
  local before, after, seen_b, seen_a = {}, {}, {}, {}
  local function add(list, seen, topic_id)
    local topic = by_topic[topic_id]
    local cid = topic and topic.course and str(topic.course)
    if cid and by_course[cid] and not seen[cid] and not this[cid] then
      seen[cid] = true
      list[#list + 1] = by_course[cid]
    end
  end
  for _, link in ipairs(meta.links or {}) do
    for _, from in ipairs(as_list(link["from"])) do
      for _, to in ipairs(as_list(link["to"])) do
        if mine[to] and not mine[from] then add(before, seen_b, from) end
        if mine[from] and not mine[to] then add(after, seen_a, to) end
      end
    end
  end
  return before, after
end

local function course_inlines(courses, term)
  local out = pandoc.Inlines({})
  for i, c in ipairs(courses) do
    if i > 1 then out:insert(pandoc.Str(", ")) end
    out:insert(course_link(c, term))
  end
  return out
end

local function add_note(doc)
  if not quarto.doc.is_format("html") or quarto.doc.is_format("revealjs") then return nil end
  local opts = doc.meta["course-notes"]
  local site = setting(opts, "site-url", nil)
  if not site then return nil end
  local here = page_url(site)
  if not here then return nil end
  local url = setting(opts, "data", DATA_URL)
  local max_age = tonumber(setting(opts, "max-age", "")) or MAX_AGE
  local meta = load(url, max_age)
  if not meta then
    warn("no course-connections data from " .. url)
    return nil
  end
  local mine = {}
  for _, t in ipairs(meta.topics) do
    if t.url and t.id then
      local turl = str(t.url)
      if turl == here or turl:sub(1, #here + 1) == here .. "#" then
        mine[str(t.id)] = true
      end
    end
  end
  if next(mine) == nil then return nil end
  local before, after = related_courses(meta, mine)
  if #before == 0 and #after == 0 then return nil end
  local term = meta.banner_term and str(meta.banner_term) or ""
  local items = {}
  if #before > 0 then
    items[#items + 1] = { pandoc.Plain(pandoc.Inlines({ pandoc.Strong("Before this: ") }) .. course_inlines(before, term)) }
  end
  if #after > 0 then
    items[#items + 1] = { pandoc.Plain(pandoc.Inlines({ pandoc.Strong("After this: ") }) .. course_inlines(after, term)) }
  end
  local blocks = {
    pandoc.BulletList(items),
    pandoc.Para({
      pandoc.Str("Each link opens the course's catalog entry. "),
      pandoc.Str("The topic-by-topic links are on "),
      pandoc.Link(setting(opts, "map-title", MAP_TITLE), setting(opts, "map", MAP_URL)),
      pandoc.Str("."),
    }),
  }
  local note = quarto.Callout({
    type = "note",
    title = setting(opts, "title", TITLE),
    appearance = "simple",
    collapse = true,
    content = blocks,
  })
  -- Before the page's bibliography (the References heading, or a top-level
  -- `::: {#refs}` Div and the heading just above it), else at the end.
  local pos = #doc.blocks + 1
  for i, b in ipairs(doc.blocks) do
    if b.t == "Header" and b.identifier == "references" then pos = i; break end
    if b.t == "Div" and b.identifier == "refs" then
      pos = (i > 1 and doc.blocks[i - 1].t == "Header") and i - 1 or i
      break
    end
  end
  table.insert(doc.blocks, pos, note)
  return doc
end

-- The data lives in another repository, so a mistake there (a link that names
-- a topic the data does not define) must not stop the render of every page
-- that uses this filter: report it and leave the page without the note.
function Pandoc(doc)
  local ok, result = pcall(add_note, doc)
  if not ok then
    warn(tostring(result))
    return nil
  end
  return result
end
