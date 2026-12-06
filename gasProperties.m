function g = gasProperties(name)
%   g = gasProperties('Air') returns
%       cp [kJ/kg-K], R [kJ/kg-K], cv [kJ/kg-K], k = cp/cv
%   Selected fluids: Air, Steam, Nitrogen, Carbon Dioxide, Helium.
%   Steam is treated as an ideal gas, the simulator only works with steam as superheated vapor.
%   Values taken from TA.5 (constant specific heats).
switch name
    case 'Air',            cp = 1.004;  R = 0.2870;
    case 'Steam',          cp = 1.872;  R = 0.4615;
    case 'Nitrogen',       cp = 1.042;  R = 0.2968;
    case 'Carbon Dioxide', cp = 0.842;  R = 0.1889;
    case 'Helium',         cp = 5.193;  R = 2.0771;
    otherwise
        error('gasProperties:unknownGas','Unknown working fluid "%s".',name);
end
g.name = name;
g.cp   = cp;
g.R    = R;
g.cv   = cp - R;
g.k    = cp/(cp - R);
end
