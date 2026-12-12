/// A client that connects while a spritesheet is still generating in SSasset_loading calls ensure_ready() on it.
/// That call must wait for the queued generation rather than poll the same rust-g job: only one caller can collect
/// a job's result, so the other failed with "UNKNOWN ERROR: NO SUCH JOB" and assets_generating was counted down twice.
/datum/unit_test/spritesheet_concurrent_generation

/datum/asset/spritesheet_batched/unit_test_concurrent
	name = "unit_test_concurrent"

/datum/asset/spritesheet_batched/unit_test_concurrent/create_spritesheets()
	insert_icon("box", uni_icon('icons/obj/storage/box.dmi', "box"))

/datum/unit_test/spritesheet_concurrent_generation/Run()
	var/datum/asset/spritesheet_batched/unit_test_concurrent/sheet = new // UNIT_TESTS builds generate it right away
	GLOB.asset_datums -= sheet.type
	sheet.fully_generated = FALSE
	sheet.job_id = null
	sheet.cache_result = null
	fdel("[ASSET_CROSS_ROUND_SMART_CACHE_DIRECTORY]/spritesheet_cache.[sheet.name].json") // so it can't load from the cache
	var/generating_before = SSasset_loading.assets_generating

	sheet.queued_generation() // starts the rust-g job, then sleeps until it's done
	if(!sheet.getting_genned)
		TEST_NOTICE(src, "the rust-g job finished before the queued generation had to wait; nothing to race")
		return

	sheet.ensure_ready()
	TEST_ASSERT(sheet.fully_generated, "ensure_ready() returned before the spritesheet was generated")
	UNTIL(!sheet.getting_genned)
	TEST_ASSERT_EQUAL(SSasset_loading.assets_generating, generating_before, "assets_generating should be back where it was")
