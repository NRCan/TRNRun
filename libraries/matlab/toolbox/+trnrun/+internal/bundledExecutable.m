function path = bundledExecutable(executableName)
    %BUNDLEDEXECUTABLE Return the path of a native executable shipped in toolbox/bin.

    toolboxFolder = fileparts(fileparts(fileparts(mfilename("fullpath"))));
    path = string(fullfile(toolboxFolder, "bin", executableName));
end
