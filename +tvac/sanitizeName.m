function name = sanitizeName(value)
%SANITIZENAME Convert a filename or label into a MATLAB-safe short name.

name = string(matlab.lang.makeValidName(char(string(value))));
if strlength(name) == 0
    name = "recording";
end
end

