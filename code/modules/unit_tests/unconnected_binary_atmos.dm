/// A binary atmos device that is on with nothing connected to its output (as when one was just built) has no output
/// pipeline. process_atmos() used to read parents[2].air anyway: a runtime on every SSair tick. It now returns there,
/// so the device does what it did before (nothing; the runtime stopped it at the same point).
/datum/unit_test/unconnected_binary_atmos

/datum/unit_test/unconnected_binary_atmos/Run()
	var/list/device_types = list(
		/obj/machinery/atmospherics/components/binary/pump,
		/obj/machinery/atmospherics/components/binary/passive_gate,
		/obj/machinery/atmospherics/components/binary/temperature_gate,
		/obj/machinery/atmospherics/components/binary/pressure_valve,
	)
	for(var/device_type in device_types)
		var/obj/machinery/atmospherics/components/binary/device = allocate(device_type)
		TEST_ASSERT_NULL(device.parents[2], "[device_type] should have no output pipeline with nothing connected")
		device.on = TRUE
		device.set_machine_stat(NONE) // operational, whatever the test area's power
		var/datum/gas_mixture/input_air = device.airs[1]
		input_air.set_temperature(T20C)
		input_air.add_gas(/datum/gas/oxygen)
		input_air.moles[/datum/gas/oxygen] = 100
		device.process_atmos()
		TEST_ASSERT_EQUAL(input_air.total_moles(), 100, "[device_type] moved gas with nothing connected to its output")
