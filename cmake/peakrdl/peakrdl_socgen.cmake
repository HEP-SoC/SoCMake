#[[[ @module peakrdl_socgen
#]]
include("${CMAKE_CURRENT_LIST_DIR}/../utils/socmake_message.cmake")

#[[[
# Create a target for invoking PeakRDL-socgen on IP_LIB.
#
# PeakRDL-socgen generates top verilog file that connects the IP blocks.
#
# PeakRDL-socgen can be found on this `link <https://gitlab.cern.ch/socmake/PeakRDL-socgen>`_
#
# Function expects that **IP_LIB** *INTERFACE_LIBRARY* has **SYSTEMRDL_SOURCES** property set with a list of
# SystemRDL files to be used as inputs. To set the SYSTEMRDL_SOURCES property use the ip_sources()
# function from SoCMake (internally using `set_property()
# <https://cmake.org/cmake/help/latest/command/set_property.html>`_ CMake function):
#
# .. code-block:: cmake
#
#    ip_sources(IP_LIB LANGUAGE [SYSTEMRDL|SYSTEMVERILOG|...] ${PROJECT_SOURCE_DIR}/file.rdl)
#
# Additionally it is possible to inject custom Verilog code inside the generated verilog code.
# In order to inject files its necessary to do 2 things:
# * Name of the file needs to be <name-of-the-subsystem_<whatever>.v/sv for
# example apb_subsystem_plic_irq.v
# * Set the SOCGEN_INJECT_V_FILES property of IP_LIB like shown below, it is
# possible to provide multiple files. Another option is to pass the parameter INJECT_V_FILES
# as parameter to the function.
#
# .. code-block:: cmake
#
#    set_property(TARGET <your-lib> PROPERTY SOCGEN_INJECT_V_FILES
#                 ${PROJECT_SOURCE_DIR}/apb_subsystem_plic_irq.v)
#
#
# This function will append verilog files generated to the **SOURCES** property of the **IP_LIB**.
#
# PeakRDL-socgen also generates a graphviz .dot file as a visualization of the generated architecture.
#
# :param IP_LIB: The target IP library, it needs to have SYSTEMRDL_SOURCES property set with a list of SystemRDL files.
# :type IP_LIB: string
#
# **Keyword Arguments**
#
# :keyword USE_INCLUDE: use verilog include preprocessor directive instead of embedding injected
# code directly into generated verilog. By default embedding is used.
# :type USE_INCLUDE: option
# :keyword GEN_DOT: enable generation of graphviz dot file along with verilog files
# :type GEN_DOT: option
# :keyword OUTDIR: output directory in which the files will be generated, if omitted
# ${BINARY_DIR}/socgen will be used.
# :type OUTDIR: string path
# :keyword INJECT_V_FILES: list of Verilog or SV files to be injected into the subsystems.
# :type INJECT_V_FILES: List[string path]
# :keyword TMR: generate the TMR version of the SoC from its non-TMR SystemRDL description. The subsystem
# signals are triplicated, their interfaces are mapped to their TMR counterpart, and the leaf modules are
# replaced by their TMR definition (<type_name><TMR_SUFFIX>), which must be in the SystemRDL sources of the
# linked TMR IPs.
# :type TMR: option
# :keyword TMR_SUFFIX: suffix appended to the non-TMR type names in TMR mode (default: TMR).
# :type TMR_SUFFIX: string
# :keyword INTF_MAP: non-TMR to TMR interface struct mapping overriding the default one declared by the
# interface nodes (e.g., apb_intf=apb_rt_intf).
# :type INTF_MAP: List[string]
# :keyword TMR_INTF_PARAMS: values of the TMR interface struct members without non-TMR counterpart, overriding
# the default value of the TMR interface node (e.g., apb_rt_intf.SECDED_DATA=1).
# :type TMR_INTF_PARAMS: List[string]
# :keyword INTC_PKG: generate the interconnect configuration in a separate <top>_intc_pkg package, so
# soc_addr_map_pkg only contains the memory map, including the children not present in the design
# (ispresent = false). The memory map is then the same for all the designs generated from a SystemRDL
# description (e.g., non-TMR and TMR).
# :type INTC_PKG: option
#]]
function(peakrdl_socgen IP_LIB)
    set(options USE_INCLUDE GEN_DOT TMR INTC_PKG)
    set(oneValueArgs OUTDIR TMR_SUFFIX)
    set(multiValueArgs INJECT_V_FILES PARAMETERS INTF_MAP TMR_INTF_PARAMS)

    cmake_parse_arguments(
        ARG
        "${options}"
        "${oneValueArgs}"
        "${multiValueArgs}"
        ${ARGN}
    )
    if(ARG_UNPARSED_ARGUMENTS)
        socmake_message(FATAL_ERROR "${CMAKE_CURRENT_FUNCTION} passed unrecognized argument "
                "${ARG_UNPARSED_ARGUMENTS}"
        )
    endif()

    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../hwip.cmake")
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../utils/find_python.cmake")

    alias_dereference(reallib ${IP_LIB})
    get_target_property(BINARY_DIR ${reallib} BINARY_DIR)

    if(NOT ARG_OUTDIR)
        set(OUTDIR ${BINARY_DIR}/socgen)
    else()
        set(OUTDIR ${ARG_OUTDIR})
    endif()

    get_target_property(SOCGEN_INJECT_V_FILES ${reallib} SOCGEN_INJECT_V_FILES)
    if(NOT SOCGEN_INJECT_V_FILES)
        unset(SOCGEN_INJECT_V_FILES)
    endif()
    if(ARG_INJECT_V_FILES OR SOCGEN_INJECT_V_FILES)
        set(INJECT_V_FILES ${ARG_INJECT_V_FILES} ${SOCGEN_INJECT_V_FILES})
        set(ARG_INJECT_V_FILES --vinject ${INJECT_V_FILES})
    else()
        unset(ARG_INJECT_V_FILES)
        unset(INJECT_V_FILES)
    endif()

    if(ARG_USE_INCLUDE)
        set(ARG_USE_INCLUDE --use-include)
        unset(ADDITIONAL_DEPENDS)
        # Add directories to INCLUDE_DIRECTORIES if --use-include is used
        get_ip_include_directories(INC_DIRS ${reallib} SYSTEMVERILOG)
        foreach(f ${INJECT_V_FILES})
            get_filename_component(dir ${f} DIRECTORY)
            if(NOT ${dir} IN_LIST INC_DIRS)
                ip_include_directories(${reallib} SYSTEMVERILOG ${dir})
            endif()
        endforeach()
    else()
        set(ADDITIONAL_DEPENDS ${INJECT_V_FILES})
        unset(ARG_USE_INCLUDE)
    endif()

    if(ARG_GEN_DOT)
        set(SOCGEN_DOT_FILES ${OUTDIR}/soc_diagram.dot)
        set_source_files_properties(
            ${SOCGEN_DOT_FILES}
            PROPERTIES GENERATED TRUE
        )
        ip_sources(${reallib} GRAPHVIZ  ${SOCGEN_DOT_FILES})
        set(ARG_GEN_DOT --gen-dot)
    else()
        unset(ARG_GEN_DOT)
    endif()

    unset(TMR_ARGS)
    if(ARG_TMR)
        set(TMR_ARGS --tmr)
        if(ARG_TMR_SUFFIX)
            list(APPEND TMR_ARGS --tmr-suffix ${ARG_TMR_SUFFIX})
        endif()
        if(ARG_INTF_MAP)
            list(APPEND TMR_ARGS --intf-map ${ARG_INTF_MAP})
        endif()
        if(ARG_TMR_INTF_PARAMS)
            list(APPEND TMR_ARGS --tmr-intf-param ${ARG_TMR_INTF_PARAMS})
        endif()
    endif()

    if(ARG_INTC_PKG)
        set(ARG_INTC_PKG --intc-pkg)
    else()
        unset(ARG_INTC_PKG)
    endif()

    # Used to overwrite the top level parameters
    set(OVERWRITTEN_PARAMETERS "")
    if(ARG_PARAMETERS)
        foreach(PARAM ${ARG_PARAMETERS})
            set(OVERWRITTEN_PARAMETERS "${OVERWRITTEN_PARAMETERS}" "-P${PARAM}")
        endforeach()
    endif()

    get_ip_sources(RDL_SOCGEN_GLUE ${reallib} SYSTEMRDL_SOCGEN)
    get_ip_sources(SYSTEMRDL_SOURCES ${reallib} SYSTEMRDL)
    get_ip_include_directories(INC_DIRS ${reallib} SYSTEMRDL)
    get_ip_compile_definitions(COMP_DEFS ${reallib} SYSTEMRDL)

    # Get SystemRDL include directories
    get_ip_include_directories(INC_DIRS ${reallib} SYSTEMRDL)
    if(INC_DIRS)
        set(INCDIR_ARG -I ${INC_DIRS})
    endif()

    if(NOT SYSTEMRDL_SOURCES)
        socmake_message(FATAL_ERROR "Library ${reallib} does not have SYSTEMRDL_SOURCES property set,
                unable to run ${CMAKE_CURRENT_FUNCTION}"
        )
    endif()

    unset(INCDIRS_ARG)
    foreach(incdir ${INC_DIRS})
        list(APPEND INCDIRS_ARG -I${incdir})
    endforeach()

    unset(COMPDEFS_ARG)
    foreach(compdefs ${COMP_DEFS})
        list(APPEND COMPDEFS_ARG -D${compdefs})
    endforeach()

    find_python3()
    set(cmd
        ${Python3_EXECUTABLE}
        -m
        peakrdl
        socgen
        --intfs
        ${RDL_SOCGEN_GLUE}
        ${INCDIR_ARG}
        -o
        ${OUTDIR}
        ${SYSTEMRDL_SOURCES}
        ${INCDIRS_ARG}
        ${COMPDEFS_ARG}
        ${ARG_USE_INCLUDE}
        ${ARG_INJECT_V_FILES}
        ${ARG_GEN_DOT}
        ${ARG_INTC_PKG}
        ${OVERWRITTEN_PARAMETERS}
        # Last because --intf-map and --tmr-intf-param take a variable number of values
        ${TMR_ARGS}
    )
    set(cmd_lf ${cmd} --list-files)

    # Call peakrdl-socgen with --list-files option to get the list of headers
    execute_process(
        OUTPUT_VARIABLE V_GEN
        ERROR_VARIABLE ERROR_MSG
        COMMAND ${cmd_lf}
    )
    if(V_GEN)
        string(REPLACE " " ";" V_GEN "${V_GEN}")
        string(REPLACE "\n" "" V_GEN "${V_GEN}")
        list(REMOVE_DUPLICATES V_GEN)
    else()
        string(REPLACE ";" " " cmd_str "${cmd_lf}")
        socmake_message(FATAL_ERROR "Error no files generated from ${CMAKE_CURRENT_FUNCTION} for ${reallib},
                output of --list-files option: ${V_GEN} error output: ${ERROR_MSG} \n
                Command Called: \n ${cmd_str}"
        )
    endif()

    set_source_files_properties(${V_GEN} PROPERTIES GENERATED TRUE)
    ip_sources(${reallib} SYSTEMVERILOG ${V_GEN})

    set(STAMP_FILE "${BINARY_DIR}/${reallib}_${CMAKE_CURRENT_FUNCTION}.stamp")
    set(DESCRIPTION
        "Generate SoC verilog for \"${reallib}\" with ${CMAKE_CURRENT_FUNCTION}"
    )

    add_custom_command(
        OUTPUT ${V_GEN} ${SOCGEN_DOT_FILES} ${STAMP_FILE}
        COMMAND ${cmd}
        COMMAND touch ${STAMP_FILE}
        DEPENDS ${SYSTEMRDL_SOURCES} ${ADDITIONAL_DEPENDS}
        COMMENT ${DESCRIPTION}
    )

    add_custom_target(
        ${reallib}_socgen
        DEPENDS ${V_GEN} ${SOCGEN_DOT_FILES} ${SOCGEN_DOT_FILES} ${STAMP_FILE}
    )
    set_property(TARGET ${reallib}_socgen PROPERTY DESCRIPTION ${DESCRIPTION})

    add_dependencies(${reallib} ${reallib}_socgen)
endfunction()
