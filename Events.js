// Reading the Google Calendar cache that bin/gcal-sync writes. Pure JS, no Qt,
// so it can be checked under node. The cache is our own file, but it carries
// text from Google, so everything is bounded and type-checked on the way in.

var MAX_EVENTS = 3000
var COLOR = /^#[0-9a-f]{6}$/i
var DAY_KEY = /^\d{4}-\d{2}-\d{2}$/
// The same allowlists bin/gcal-sync applies, checked again before anything is
// handed to Qt.openUrlExternally.
var MEET_URL = /^https:\/\/[a-z0-9.-]+\.[a-z]{2,}\/[A-Za-z0-9._~\/?=&%+:-]*$/
var EVENT_URL = /^https:\/\/(www\.)?google\.com\/calendar\/event\?[A-Za-z0-9._~=&%+-]+$/

function url(value, pattern) {
  var text = str(value, 400)
  return pattern.test(text) ? text : ""
}

var ERROR_CODES = ["", "setup", "no-account", "auth", "network"]

function emptyCache() {
  return { updated: 0, error: "", errorCode: "", account: "", events: [], days: {} }
}

function str(value, limit) {
  return typeof value === "string" ? value.slice(0, limit) : ""
}

function num(value) {
  return typeof value === "number" && isFinite(value) ? value : 0
}

function parseCache(text) {
  var raw
  try { raw = JSON.parse(String(text || "")) } catch (e) { return emptyCache() }
  if (!raw || typeof raw !== "object" || raw.version !== 1) return emptyCache()

  var events = []
  var list = Array.isArray(raw.events) ? raw.events.slice(0, MAX_EVENTS) : []
  for (var i = 0; i < list.length; i++) {
    var ev = list[i] || {}
    events.push({
      title: str(ev.title, 200),
      location: str(ev.location, 200),
      calendar: str(ev.calendar, 120),
      color: COLOR.test(String(ev.color)) ? String(ev.color) : "",
      allDay: ev.allDay === true,
      start: num(ev.start),
      end: num(ev.end),
      meet: url(ev.meet, MEET_URL),
      meetName: str(ev.meetName, 60),
      link: url(ev.link, EVENT_URL),
      organizer: str(ev.organizer, 120),
      attendees: Math.max(0, Math.min(10000, Math.round(num(ev.attendees))))
    })
  }

  var days = {}
  var rawDays = raw.days && typeof raw.days === "object" ? raw.days : {}
  for (var key in rawDays) {
    if (!DAY_KEY.test(key) || !Array.isArray(rawDays[key])) continue
    var indices = []
    for (var j = 0; j < rawDays[key].length && j < 100; j++) {
      var index = rawDays[key][j]
      if (typeof index === "number" && index >= 0 && index < events.length) indices.push(index)
    }
    if (indices.length > 0) days[key] = indices
  }

  var code = ERROR_CODES.indexOf(raw.errorCode) >= 0 ? raw.errorCode : (str(raw.error, 200) !== "" ? "network" : "")
  return { updated: num(raw.updated), error: str(raw.error, 200), errorCode: code, account: str(raw.account, 200),
    events: events, days: days }
}

// All-day first, then by start time.
function eventsForDay(cache, key) {
  var indices = (cache && cache.days && cache.days[key]) || []
  var out = []
  for (var i = 0; i < indices.length; i++) out.push(cache.events[indices[i]])
  out.sort(function(a, b) {
    if (a.allDay !== b.allDay) return a.allDay ? -1 : 1
    return a.start - b.start
  })
  return out
}

// One dot per calendar that has something that day, at most `limit`.
function dotColors(cache, key, limit) {
  var events = eventsForDay(cache, key)
  var colors = []
  for (var i = 0; i < events.length && colors.length < limit; i++)
    if (colors.indexOf(events[i].color) === -1) colors.push(events[i].color)
  return colors
}

function pad2(n) {
  return (n < 10 ? "0" : "") + n
}

function keyForMs(ms) {
  var d = new Date(ms)
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

// Local noon, like the panel's month math, so DST never moves the day.
function dateFromKey(key) {
  var parts = String(key).split("-")
  if (parts.length !== 3) return new Date()
  return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12)
}

// The timed event on now, else the next one later today: what the highlight
// at the top of the agenda shows. Null when the day has nothing left.
function nowOrNext(cache, nowMs) {
  var events = eventsForDay(cache, keyForMs(nowMs))
  var next = null
  for (var i = 0; i < events.length; i++) {
    var ev = events[i]
    if (ev.allDay) continue
    if (ev.start <= nowMs && nowMs < ev.end) return { event: ev, now: true }
    if (ev.start > nowMs && next === null) next = ev
  }
  return next ? { event: next, now: false } : null
}

function minutesBetween(a, b) {
  return Math.max(0, Math.round((b - a) / 60000))
}

function counts(events) {
  var allDay = 0, timed = 0
  for (var i = 0; i < events.length; i++) {
    if (events[i].allDay) allDay++
    else timed++
  }
  return { allDay: allDay, timed: timed }
}

function isOver(ev, nowMs) {
  return !ev.allDay && ev.end > 0 && ev.end <= nowMs
}

var DAY_URL = /^https:\/\/calendar\.google\.com\/calendar\/r\/day\/\d{4}\/\d{1,2}\/\d{1,2}$/

// Google Calendar's day view for a yyyy-MM-dd key.
function dayUrl(key) {
  if (!DAY_KEY.test(String(key))) return ""
  var p = String(key).split("-")
  return "https://calendar.google.com/calendar/r/day/" + Number(p[0]) + "/" + Number(p[1]) + "/" + Number(p[2])
}

function safeLink(value) {
  var text = typeof value === "string" ? value : ""
  if (MEET_URL.test(text) || EVENT_URL.test(text) || DAY_URL.test(text)) return text.slice(0, 400)
  return ""
}
