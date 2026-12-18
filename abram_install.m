%% ABRAM INSTALLATION %%

v = 'v1.8';

% MATLAB environment
if ispc
    op_sys = 'Windows';
    user_path = userpath;
elseif ismac
    op_sys = 'MacOS';
    user_path = userpath;
elseif isunix
    op_sys = 'Linux/UNIX';
    user_path = userpath; 
    if isempty(user_path)
        userpath(fullfile('/home',getenv('USER')))
        user_path = userpath;
    end
else
    error('Unknown operating system. ABRAM can not be installed :(');
end

if isfile("abram_install.m")
    % SAVE INSTALL TO PATH
    if isfile(fullfile(user_path,"abram_install.m"))
        delete(fullfile(user_path,"abram_install.m"))
    end
    copyfile("abram_install.m",user_path)
    % SAVE PATH TREE
    writelines(["function abram_home_path = abram_home()", join(["abram_home_path = '",pwd,"';"],''),"end"],'abram_home.m')
    if isfile(fullfile(user_path,"abram_home.m"))
        delete(fullfile(user_path,"abram_home.m"))
    end
    movefile('abram_home.m',user_path)
    % VERSIONING
    [vg, ~] = system('git --version');
    if vg == 0
        writelines(["function v = abram_version()", "oldWD = pwd; cd(abram_home); [s,t] = system('git describe --tags --abbrev=0'); if s==0; v = strtrim(t); else; v = []; end; cd(oldWD)","end"],'abram_version.m')
    else
        writelines(["function v = abram_version()", join(["v = '",v,"';"],''),"end"],'abram_version.m')
    end
    if isfile(fullfile(user_path,"abram_version.m"))
        delete(fullfile(user_path,"abram_version.m"))
    end
    movefile('abram_version.m',user_path)
end

% Path
addpath(genpath(abram_home()))
if ~isfile(fullfile(abram_home(), "abram_install.m"))
    error('The registered abram path is wrong. Please run again abram_install() from ABRAM main directory')
end

% Check that CVT is installed
rmpath(fullfile(abram_home(), 'code\lib\cvt'))
if isempty(which('cvt_home.m'))
    try
        cd(fullfile(abram_home(), 'code\lib\cvt'))
        cvt_install();
        addpath(genpath(cvt_home()))
        cd('..\..\..')
    catch
        error('CVT submodule not found. Please install CVT using git submodule or download it from https://github.com/andrepiz/cvt')
    end
else
    addpath(genpath(cvt_home()))
end

% Remove debug folder from path if it exists
debug_path = fullfile(abram_home(), 'debug');
if isfolder(debug_path)
    rmpath(genpath(debug_path))
end

% DISPLAY
fprintf(['*** ABRAM ',abram_version(),' installed in ', op_sys, '. Have fun! ***\n'])