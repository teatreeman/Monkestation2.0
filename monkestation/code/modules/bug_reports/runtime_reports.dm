// Automatic runtime capture for the OpenDream server: /world/Error counts every runtime per source line
// (aggregate_runtime(), a couple of list operations), and SSruntime_reports writes the round's totals to the
// `runtime_report` table in one batched query every 10 minutes, at round end and at shutdown.
// Bugs can then be found and fixed without anyone reporting them: db/bugs.sh runtimes.

/// Distinct source lines tracked per round; further new ones are only counted in GLOB.runtime_aggregate_dropped
#define RUNTIME_AGGREGATE_MAX_SOURCES 1000
/// Rows per INSERT
#define RUNTIME_REPORT_BATCH 100
/// Longest message stored
#define RUNTIME_REPORT_MAX_MESSAGE 1000

/// The round's runtimes from one source line.
/datum/runtime_aggregate
	var/file
	var/line
	/// First message seen this round
	var/message
	var/last_message
	var/count = 0
	/// REALTIMEOFDAY
	var/first_seen
	var/last_seen
	/// Changed since the last write to the database
	var/dirty = TRUE

/// "file:line" => /datum/runtime_aggregate, for this round
GLOBAL_LIST_EMPTY(runtime_aggregate)
GLOBAL_PROTECT(runtime_aggregate)
GLOBAL_VAR_INIT(runtime_aggregate_dropped, 0)

/// Called by /world/Error for every runtime, silenced ones included. Keep it cheap and runtime-free.
/proc/aggregate_runtime(file, line, message)
	var/list/aggregate = GLOB.runtime_aggregate
	if(!aggregate) // a runtime during global init
		return
	var/key = "[file]:[line]"
	var/datum/runtime_aggregate/entry = aggregate[key]
	var/now = REALTIMEOFDAY
	if(!entry)
		if(length(aggregate) >= RUNTIME_AGGREGATE_MAX_SOURCES)
			GLOB.runtime_aggregate_dropped++
			return
		entry = new
		entry.file = "[file]"
		entry.line = isnum(line) ? line : 0
		entry.message = "[message]"
		entry.first_seen = now
		aggregate[key] = entry
	entry.count++
	entry.last_seen = now
	entry.last_message = message
	entry.dirty = TRUE

/proc/cmp_runtime_aggregate_last_seen(datum/runtime_aggregate/a, datum/runtime_aggregate/b)
	return b.last_seen - a.last_seen

/// Up to max_entries distinct runtimes of this round, most recent first, one per line: "COUNTx file:line (Ns ago): message"
/proc/recent_runtimes_text(max_entries = 20)
	var/list/entries = list()
	for(var/key in GLOB.runtime_aggregate)
		entries += GLOB.runtime_aggregate[key]
	if(!length(entries))
		return null
	sortTim(entries, GLOBAL_PROC_REF(cmp_runtime_aggregate_last_seen))
	var/now = REALTIMEOFDAY
	var/list/lines = list()
	for(var/datum/runtime_aggregate/entry as anything in entries)
		if(length(lines) >= max_entries)
			break
		lines += "[entry.count]x [entry.file]:[entry.line] ([round((now - entry.last_seen) / 10)]s ago): [copytext_char("[entry.last_message]", 1, 300)]"
	return lines.Join("\n")

SUBSYSTEM_DEF(runtime_reports)
	name = "Runtime Reports"
	flags = SS_NO_INIT | SS_BACKGROUND | SS_KEEP_TIMING
	wait = 10 MINUTES
	runlevels = RUNLEVEL_LOBBY | RUNLEVELS_DEFAULT
	/// world.time until which a write is in progress (a time, not a flag, so a runtime mid-write can't block writes for good)
	var/flush_lock_until = 0

/datum/controller/subsystem/runtime_reports/stat_entry(msg)
	msg = "Sources:[length(GLOB.runtime_aggregate)]|Dropped:[GLOB.runtime_aggregate_dropped]"
	return ..()

/datum/controller/subsystem/runtime_reports/fire(resumed)
	INVOKE_ASYNC(src, PROC_REF(flush))

/datum/controller/subsystem/runtime_reports/Shutdown()
	flush_lock_until = 0
	flush(async = FALSE)

/// Writes the runtimes that changed since the last write. Rows hold the round's running totals, so a retry is harmless.
/datum/controller/subsystem/runtime_reports/proc/flush(async = TRUE)
	if(flush_lock_until > world.time || !GLOB.round_id || !CONFIG_GET(flag/sql_enabled) || !SSdbcore.IsConnected())
		return
	var/list/dirty_entries = list()
	for(var/key in GLOB.runtime_aggregate)
		var/datum/runtime_aggregate/entry = GLOB.runtime_aggregate[key]
		if(entry.dirty)
			entry.dirty = FALSE
			dirty_entries += entry
	if(!length(dirty_entries))
		return
	flush_lock_until = world.time + 2 MINUTES
	var/now = REALTIMEOFDAY
	var/revision = GLOB.revdata?.commit
	var/list/od_info = opendream_build_info()
	var/od_revision = od_info["commit"]
	var/list/special_columns = list(
		"first_seen" = "NOW() - INTERVAL ? SECOND",
		"last_seen" = "NOW() - INTERVAL ? SECOND",
	)
	var/on_duplicate = "\nON DUPLICATE KEY UPDATE count = VALUES(count), last_seen = VALUES(last_seen), last_message = VALUES(last_message), revision = VALUES(revision), od_revision = VALUES(od_revision)"
	for(var/start in 1 to length(dirty_entries) step RUNTIME_REPORT_BATCH)
		var/list/batch = dirty_entries.Copy(start, min(start + RUNTIME_REPORT_BATCH, length(dirty_entries) + 1))
		var/list/rows = list()
		for(var/datum/runtime_aggregate/entry as anything in batch)
			rows += list(list(
				"round_id" = GLOB.round_id,
				"file" = copytext_char(entry.file, 1, 256),
				"line" = entry.line,
				"message" = copytext_char(entry.message, 1, RUNTIME_REPORT_MAX_MESSAGE + 1),
				"last_message" = copytext_char("[entry.last_message]", 1, RUNTIME_REPORT_MAX_MESSAGE + 1),
				"count" = entry.count,
				"first_seen" = max(0, round((now - entry.first_seen) / 10)),
				"last_seen" = max(0, round((now - entry.last_seen) / 10)),
				"revision" = revision,
				"od_revision" = od_revision,
			))
		if(!SSdbcore.MassInsert(format_table_name("runtime_report"), rows, duplicate_key = on_duplicate, async = async, special_columns = special_columns))
			for(var/datum/runtime_aggregate/entry as anything in batch)
				entry.dirty = TRUE // try again next time
	flush_lock_until = 0

#undef RUNTIME_AGGREGATE_MAX_SOURCES
#undef RUNTIME_REPORT_BATCH
#undef RUNTIME_REPORT_MAX_MESSAGE
