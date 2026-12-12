// "Bug Reports" admin verb: a plain browse() page over the `bug_report` table (see bug_reports.dm).
// Lists reports, shows one with its full context, and lets admins change its status or add a dev note.

#define BUG_REPORT_PANEL_ROWS 100

GLOBAL_LIST_INIT(bug_report_statuses, list("open", "fixed", "wontfix", "duplicate"))
GLOBAL_DATUM_INIT(bug_report_panel, /datum/bug_report_panel, new)

ADMIN_VERB(bug_reports_panel, R_ADMIN, FALSE, "Bug Reports", "Browse players' bug reports and change their status.", ADMIN_CATEGORY_MAIN)
	GLOB.bug_report_panel.show_list(user, "open")

/datum/bug_report_panel

/datum/bug_report_panel/proc/link_to(text, params)
	return "<a href='byond://?src=[REF(src)];[HrefToken()];[params]'>[text]</a>"

/datum/bug_report_panel/proc/open_page(client/user, html)
	var/datum/browser/popup = new(user.mob, "bug_reports", "Bug Reports", 900, 650)
	popup.set_content(html)
	popup.open()

/datum/bug_report_panel/proc/show_list(client/user, filter = "open")
	if(!SSdbcore.Connect())
		to_chat(user, span_warning("Couldn't connect to the database."))
		return
	if(!(filter in GLOB.bug_report_statuses))
		filter = null
	var/datum/db_query/query = SSdbcore.NewQuery({"
		SELECT id, DATE_FORMAT(datetime, '%Y-%m-%d %H:%i'), round_id, ckey, category, status, title
		FROM [format_table_name("bug_report")]
		[filter ? "WHERE status = :status" : ""]
		ORDER BY id DESC LIMIT [BUG_REPORT_PANEL_ROWS]
	"}, filter ? list("status" = filter) : null)
	if(!query?.warn_execute())
		qdel(query)
		return
	var/list/html = list("<p>Show: ")
	for(var/status in GLOB.bug_report_statuses + "all")
		html += (status == (filter || "all")) ? "<b>[status]</b> " : "[link_to(status, "action=list;filter=[status]")] "
	html += "| [link_to("Refresh", "action=list;filter=[filter || "all"]")]</p>"
	html += "<table style='width:100%'><tr><th>#</th><th>Time</th><th>Round</th><th>Reporter</th><th>Category</th><th>Status</th><th>Title</th></tr>"
	var/rows = 0
	while(query.NextRow())
		rows++
		var/list/item = query.item
		html += "<tr><td>[link_to(item[1], "action=view;id=[item[1]]")]</td><td>[item[2]]</td><td>[item[3]]</td><td>[html_encode(item[4])]</td>\
			<td>[html_encode(item[5])]</td><td>[item[6]]</td><td>[link_to(html_encode(item[7]), "action=view;id=[item[1]]")]</td></tr>"
	qdel(query)
	html += "</table>"
	if(!rows)
		html += "<p>No reports.</p>"
	else if(rows >= BUG_REPORT_PANEL_ROWS)
		html += "<p>Showing the newest [BUG_REPORT_PANEL_ROWS]. Use db/bugs.sh on the host for the rest.</p>"
	open_page(user, html.Join())

/datum/bug_report_panel/proc/show_report(client/user, id)
	if(!SSdbcore.Connect())
		to_chat(user, span_warning("Couldn't connect to the database."))
		return
	var/static/list/columns = list("id", "datetime", "round_id", "ckey", "mob_type", "job", "x", "y", "z", "area", "area_type",
		"map_name", "category", "title", "description", "server_revision", "od_revision", "od_build", "client_version",
		"recent_runtimes", "status", "dev_notes", "status_changed_by", "status_changed_at")
	var/datum/db_query/query = SSdbcore.NewQuery(
		"SELECT [columns.Join(", ")] FROM [format_table_name("bug_report")] WHERE id = :id",
		list("id" = id)
	)
	if(!query?.warn_execute())
		qdel(query)
		return
	if(!query.NextRow())
		qdel(query)
		to_chat(user, span_warning("Bug report #[id] not found."))
		return
	var/list/report = list()
	for(var/i in 1 to length(columns))
		report[columns[i]] = query.item[i]
	qdel(query)

	var/list/html = list("<p>[link_to("&lt;&lt; Back to the list", "action=list;filter=open")]</p>")
	html += "<h2>#[report["id"]]: [html_encode(report["title"])]</h2>"
	html += "<p>Status: <b>[report["status"]]</b>"
	if(report["status_changed_by"])
		html += " (set by [html_encode(report["status_changed_by"])] at [report["status_changed_at"]])"
	html += "<br>Set: "
	for(var/status in GLOB.bug_report_statuses)
		if(status != report["status"])
			html += "[link_to(status, "action=status;id=[report["id"]];status=[status]")] "
	html += "| [link_to("Add dev note", "action=note;id=[report["id"]]")]</p>"
	html += "<table>"
	for(var/column in list("datetime", "round_id", "ckey", "category", "mob_type", "job", "map_name", "server_revision", "od_revision", "od_build", "client_version"))
		html += "<tr><td><b>[column]</b></td><td>[html_encode(report[column])]</td></tr>"
	html += "<tr><td><b>location</b></td><td>([report["x"]], [report["y"]], [report["z"]]) [html_encode(report["area"])] [html_encode(report["area_type"])]</td></tr>"
	html += "</table>"
	html += "<h3>Description</h3><div style='white-space:pre-wrap'>[html_encode(report["description"])]</div>"
	html += "<h3>Dev notes</h3><div style='white-space:pre-wrap'>[html_encode(report["dev_notes"]) || "None"]</div>"
	html += "<h3>Recent runtimes in that round</h3><div style='white-space:pre-wrap;font-family:monospace'>[html_encode(report["recent_runtimes"]) || "None"]</div>"
	open_page(user, html.Join())

/datum/bug_report_panel/Topic(href, list/href_list)
	if(!check_rights(R_ADMIN))
		return
	var/datum/admins/holder = usr.client?.holder
	if(isnull(holder) || !holder.CheckAdminHref(href, href_list))
		return
	var/id = text2num(href_list["id"])
	switch(href_list["action"])
		if("list")
			show_list(usr.client, href_list["filter"])
		if("view")
			if(id)
				show_report(usr.client, id)
		if("status")
			var/status = href_list["status"]
			if(!id || !(status in GLOB.bug_report_statuses) || !SSdbcore.Connect())
				return
			var/datum/db_query/query = SSdbcore.NewQuery({"
				UPDATE [format_table_name("bug_report")] SET status = :status, status_changed_by = :ckey, status_changed_at = NOW()
				WHERE id = :id
			"}, list("status" = status, "ckey" = usr.ckey, "id" = id))
			if(query?.warn_execute())
				log_admin("[key_name(usr)] set bug report #[id] to [status]")
			qdel(query)
			show_report(usr.client, id)
		if("note")
			if(!id)
				return
			var/note = input(usr, "Note to add to bug report #[id]:", "Dev note") as message|null
			note = trim(copytext_char(note, 1, 2001))
			if(!length(note) || !SSdbcore.Connect())
				return
			var/datum/db_query/query = SSdbcore.NewQuery({"
				UPDATE [format_table_name("bug_report")]
				SET dev_notes = CONCAT_WS('\n', dev_notes, CONCAT(DATE_FORMAT(NOW(), '%Y-%m-%d %H:%i'), ' ', :ckey, ': ', :note))
				WHERE id = :id
			"}, list("ckey" = usr.ckey, "note" = note, "id" = id))
			if(query?.warn_execute())
				log_admin("[key_name(usr)] added a note to bug report #[id]")
			qdel(query)
			show_report(usr.client, id)

#undef BUG_REPORT_PANEL_ROWS
