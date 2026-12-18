function [isCalledByAtLeastOne, isCalledVec] = check_inside_call_by(list_fun)

s = dbstack;
insideCalls = {s.name};
isCalledVec = cellfun(@(x) any(strcmp(x, insideCalls)), list_fun);
isCalledByAtLeastOne = any(isCalledVec);

end