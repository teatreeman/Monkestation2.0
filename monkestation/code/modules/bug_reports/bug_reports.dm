// Server-side bug tracker for the OpenDream server.
// When no GitHub ISSUE_KEY is configured but SQL is enabled, the Report Bug button (/client/verb/reportissue)
// stores the report in the `bug_report` table (SQL/opendream_bug_reports.sql) instead of filing a GitHub issue.
// Every round's runtimes are also aggregated into `runtime_report` (runtime_reports.dm).
// Read and triage them with db/bugs.sh on the host, or with the "Bug Reports" admin verb (bug_report_panel.dm).

/// Minimum time between two reports from the same player
#define BUG_REPORT_COOLDOWN (2 MINUTES)
/// Reports one player may file per round
#define BUG_REPORT_MAX_PER_PLAYER 10
/// Reports the whole server accepts per round
#define BUG_REPORT_MAX_PER_ROUND 100
#define BUG_REPORT_MAX_TITLE 120
#define BUG_REPORT_MAX_DESCRIPTION 4000
/// Distinct runtimes of the round attached to each report
#define BUG_REPORT_RUNTIMES 20

GLOBAL_LIST_INIT(bug_report_categories, list("Visual", "UI-tgui", "Controls-input", "Gameplay", "Performance-lag", "Other"))
/// ckey => list(reports filed this round, world.time of the next allowed report)
GLOBAL_LIST_EMPTY(bug_report_usage)
GLOBAL_PROTECT(bug_report_usage)
GLOBAL_VAR_INIT(bug_reports_this_round, 0)
GLOBAL_PROTECT(bug_reports_this_round)

/// Where the Report Bug button files reports: "github" (ISSUE_KEY set, the upstream behaviour), "database", or null.
/proc/bug_report_backend()
	if(CONFIG_GET(string/issue_key))
		return "github"
	if(CONFIG_GET(flag/sql_enabled))
		return "database"
	return null

/// OpenDream release info, from the environment that the release's start.sh exports from its BUILD_INFO.
/// Returns list("commit" = OpenDream commit or null, "build" = release version and engine version or null).
/proc/opendream_build_info()
	var/static/list/info
	if(!info)
		var/build = world.GetConfig("env", "BUILD_VERSION")
		var/engine = world.GetConfig("env", "ENGINE_VERSION")
		if(build && engine)
			build = "[build] (engine [engine])"
		info = list("commit" = world.GetConfig("env", "OPENDREAM_COMMIT"), "build" = build || engine)
	return info

/// Returns null if this ckey may file a database bug report now, otherwise the reason why not (shown to the player).
/proc/bug_report_limit_reason(ckey)
	if(GLOB.bug_reports_this_round >= BUG_REPORT_MAX_PER_ROUND)
		return "The server has received the maximum number of bug reports for this round. Please report it next round, or adminhelp."
	var/list/usage = GLOB.bug_report_usage[ckey]
	if(!usage)
		return null
	if(usage[1] >= BUG_REPORT_MAX_PER_PLAYER)
		return "You have filed [BUG_REPORT_MAX_PER_PLAYER] bug reports this round, which is the limit. Thanks! Please file more next round."
	if(world.time < usage[2])
		return "Please wait [DisplayTimeText(usage[2] - world.time, 1)] before filing another bug report."
	return null

/// Where the reporter is and what they are playing, captured when they press Report Bug.
/client/proc/bug_report_context()
	var/list/context = list()
	var/mob/user = mob
	if(!user)
		return context
	context["mob_type"] = "[user.type]"
	context["job"] = user.mind?.assigned_role?.title
	var/turf/location = get_turf(user)
	if(location)
		context["x"] = location.x
		context["y"] = location.y
		context["z"] = location.z
		var/area/place = get_area(location)
		if(place)
			context["area"] = copytext_char("[place.name]", 1, 256)
			context["area_type"] = "[place.type]"
	context["map_name"] = SSmapping.current_map?.map_name
	return context

/// Database flow of the Report Bug button. Same plain input() prompts as the GitHub flow (no tgui, so it also works
/// when tgui is broken), plus an optional category.
/client/proc/report_issue_to_database()
	var/reason = bug_report_limit_reason(ckey)
	if(reason)
		to_chat(src, span_warning(reason))
		return
	var/list/context = bug_report_context()
	var/message = "This will file a bug report with the server's developers. It records your report along with the round ID, your position, your job and the server's recent errors."
	if(length(GLOB.revdata.testmerge))
		message += "<br>The following experimental changes are active and may be the cause of any new or sudden issues:<br>"
		message += GLOB.revdata.GetTestMergeInfo(header = FALSE, hide_silent = FALSE)
	if(tgalert(src, message, "Report Issue", "Yes", "No") != "Yes")
		return
	var/issue_title = input(src, "Please give the issue a title, you will be given another textbox to describe it in detail.", "Issue Title") as text|null
	if(!issue_title || QDELETED(src))
		return
	var/user_description = input(src, "Please describe the issue you are reporting:", "Issue Body") as message|null
	if(!user_description || QDELETED(src))
		return
	var/category = input(src, "What kind of problem is it? (optional, Cancel to skip)", "Issue Category") as null|anything in GLOB.bug_report_categories
	if(QDELETED(src))
		return
	var/id = file_bug_report(issue_title, user_description, category, context)
	if(!id)
		return
	SEND_SOUND(src, 'sound/machines/compiler/compiler-stage2.ogg')
	to_chat(src, span_notice("Bug report #[id] recorded, thanks!"))

/**
 * Stores a bug report from this client in the database, enforcing the cooldown and caps.
 * Title, description and category are untrusted player input: they are length-limited here and only ever reach SQL
 * as query parameters. Returns the new report's id, or null (after telling the player why).
 */
/client/proc/file_bug_report(title, description, category, list/context)
	title = trim(copytext_char("[title]", 1, BUG_REPORT_MAX_TITLE + 1))
	description = trim(copytext_char("[description]", 1, BUG_REPORT_MAX_DESCRIPTION + 1))
	if(!length(title) || !length(description))
		return null
	if(!(category in GLOB.bug_report_categories))
		category = null
	if(!context)
		context = bug_report_context()
	// Checked again here: a player can have several report prompts open at once.
	var/reason = bug_report_limit_reason(ckey)
	if(reason)
		to_chat(src, span_warning(reason))
		return null
	if(!SSdbcore.Connect())
		to_chat(src, span_warning("The bug report database is unavailable right now. Please adminhelp the problem instead."))
		return null

	// Reserve the slot before the query sleeps, so parallel submissions see it; given back if the insert fails.
	var/list/usage = GLOB.bug_report_usage[ckey]
	if(!usage)
		usage = list(0, 0)
		GLOB.bug_report_usage[ckey] = usage
	var/previous_next_allowed = usage[2]
	usage[1]++
	usage[2] = world.time + BUG_REPORT_COOLDOWN
	GLOB.bug_reports_this_round++

	var/list/od_info = opendream_build_info()
	var/client_version
#ifndef OPENDREAM
	client_version = "[byond_version].[byond_build]"
#endif
	var/reporter_ckey = ckey
	var/datum/db_query/query = SSdbcore.NewQuery({"
		INSERT INTO [format_table_name("bug_report")]
			(datetime, round_id, ckey, mob_type, job, x, y, z, area, area_type, map_name, category, title, description,
			server_revision, od_revision, od_build, client_version, recent_runtimes)
		VALUES (NOW(), :round_id, :ckey, :mob_type, :job, :x, :y, :z, :area, :area_type, :map_name, :category, :title, :description,
			:server_revision, :od_revision, :od_build, :client_version, :recent_runtimes)
	"}, list(
		"round_id" = GLOB.round_id,
		"ckey" = reporter_ckey,
		"mob_type" = context["mob_type"],
		"job" = context["job"],
		"x" = context["x"],
		"y" = context["y"],
		"z" = context["z"],
		"area" = context["area"],
		"area_type" = context["area_type"],
		"map_name" = context["map_name"],
		"category" = category,
		"title" = title,
		"description" = description,
		"server_revision" = GLOB.revdata?.commit,
		"od_revision" = od_info["commit"],
		"od_build" = od_info["build"],
		"client_version" = client_version,
		"recent_runtimes" = recent_runtimes_text(BUG_REPORT_RUNTIMES)
	))
	if(!query || !query.Execute())
		qdel(query)
		usage[1]--
		usage[2] = previous_next_allowed
		GLOB.bug_reports_this_round--
		if(!QDELETED(src))
			to_chat(src, span_warning("Your bug report could not be saved. Please adminhelp the problem instead."))
		return null
	. = query.last_insert_id
	qdel(query)
	log_game("BUGREPORT: #[.] filed by [reporter_ckey]: [title]")
	message_admins("BUGREPORT: Bug report #[.] filed by [QDELETED(src) ? reporter_ckey : ADMIN_LOOKUPFLW(src)], Title: [html_encode(title)]")

#undef BUG_REPORT_COOLDOWN
#undef BUG_REPORT_MAX_PER_PLAYER
#undef BUG_REPORT_MAX_PER_ROUND
#undef BUG_REPORT_MAX_TITLE
#undef BUG_REPORT_MAX_DESCRIPTION
#undef BUG_REPORT_RUNTIMES
