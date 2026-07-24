function ensureDirectories(cfg)
%ENSUREDIRECTORIES Create workflow input/output directories if missing.

dir_names = string(fieldnames(cfg.dirs));
for k = 1:numel(dir_names)
    path_value = cfg.dirs.(dir_names(k));
    if ~isfolder(path_value)
        mkdir(path_value);
    end
end
end

