function out = solveNozzleTurbine(p)

%   Variable Key:
%       P1  [kPa]   nozzle inlet pressure
%       T1  [K]     nozzle inlet temperature
%       V1  [m/s]   nozzle inlet velocity
%       dKe [kJ/kg] change in kinetic energy
%       mdot[kg/s]  mass flow rate
%       P2  [kPa]   nozzle exit pressure
%       etaN [-]    nozzle efficiency
%       P3  [kPa]   turbine exit pressure
%       V3  [m/s]   turbine exit velocity
%       etaT [-]    turbine efficiency
%       w [kJ/kg]   specific work
%       W [kW]      shaft power
%
%   CONSTRAINTS
%       Hard limits    (out.valid = false): the combination of inputs is physically impossible, so no result is shown.
%       Design limits  (out.valid = true) : the numbers are computed but the operating point is unrealistic.
%   out.issues  - struct array describing every violated limit (sev, code, title, detail, consequence, fix)
%   out.limits  - struct array listing every limit with its current value (name, value, limit, ok, kind)
%   out.warnings- one-line summaries of out.issues

g  = gasProperties(p.gas);
cp = g.cp;  R = g.R;  k = g.k;  n = (k-1)/k;
P1 = p.P1;  T1 = p.T1;  V1 = p.V1;  md = p.mdot;
nOn = logical(p.nozzleOn);
tOn = logical(p.turbineOn);
issues = struct('sev',{},'code',{},'title',{},'detail',{},'consequence',{},'fix',{});
valid = true;  orderOK = true;

%% NOZZLE
if nOn
    P2 = p.P2;
    if P2 >= P1
        valid = false;  orderOK = false;
        issues(end+1) = mkIssue('error','P2_HIGH','Nozzle exit pressure is not below the inlet pressure', ...
            sprintf('P2 = %.1f kPa, but P1 = %.1f kPa.',P2,P1), ...
            ['This is physically impossible for a nozzle. A gas speeds up only because its pressure pushes it forward, and that push exists only when the pressure falls along the flow. ' ...
             'With P2 at or above P1 there is no pressure difference to accelerate the gas, so no kinetic energy can be produced (the device would have to be a compressor that adds work).'], ...
            sprintf('Lower P2 below %.1f kPa, raise P1, or switch the nozzle OFF to bypass it.',P1));
    end
    T2i  = T1*(P2/P1)^n;
    dKEi = cp*(T1 - T2i);
    dKE  = p.etaN*dKEi;
    V2   = sqrt(max(V1^2 + 2000*dKE, 1));
    T2   = max(T1 - dKE/cp, 1);
else
    P2 = P1;  T2i = T1;  dKEi = 0;  dKE = 0;  V2 = V1;  T2 = T1;
end

%% TURBINE
T3raw = T2;
if tOn
    P3 = p.P3;  V3 = p.V3;
    if P3 >= P2
        valid = false;  orderOK = false;
        if nOn, ref = 'nozzle exit pressure P2'; else, ref = 'inlet pressure P1'; end
        issues(end+1) = mkIssue('error','P3_HIGH',['Turbine exit pressure is not below the ' ref], ...
            sprintf('P3 = %.1f kPa, but the turbine inlet pressure is %.1f kPa.',P3,P2), ...
            ['This is physically impossible for a turbine. Work is extracted only while the gas expands from a higher to a lower pressure. ' ...
             'If the exit pressure is not lower than the inlet pressure the gas cannot push on the blades, so no work can be produced.'], ...
            sprintf('Lower P3 below %.1f kPa, or raise %s, or switch the turbine OFF.',P2,ref));
    end
    T3i  = T2*(P3/P2)^n;
    dKEt = (V2^2 - V3^2)/2000;
    wi   = cp*(T2 - T3i) + dKEt;
    wa   = p.etaT*wi;
    T3raw = T2 + (dKEt - wa)/cp;
    T3   = max(T3raw, 1);
    if orderOK
        if T3raw <= 0
            valid = false;
            issues(end+1) = mkIssue('error','T3_NEGATIVE','The exit state would need a temperature below absolute zero', ...
                sprintf('The energy balance gives T3 = %.0f K.',T3raw), ...
                ['This is physically impossible. A temperature cannot fall below 0 K. The exit velocity V3 is so much higher than the jet velocity V2 that the exhaust would have to carry away ' ...
                 'more kinetic energy than the gas contains in total, so the first law cannot be satisfied.'], ...
                sprintf('Lower the turbine exit velocity V3 (it should normally be below the jet velocity V2 = %.0f m/s).',V2));
        elseif wa < 0
            valid = false;
            Vmax = sqrt(max(V2^2 + 2000*cp*(T2 - T3i), 0));
            issues(end+1) = mkIssue('error','W_NEGATIVE','Turbine work would be negative', ...
                sprintf('Actual work = %.1f kJ/kg.',wa), ...
                ['This is physically impossible for a power-producing turbine. The gas would leave with more kinetic energy than it loses in enthalpy and kinetic energy inside the turbine, ' ...
                 'so the turbine would have to be driven by the generator (it would act like a compressor or fan).'], ...
                sprintf('Lower the turbine exit velocity V3 below about %.0f m/s, or increase the pressure ratio by lowering P3.',Vmax));
        end
    end
else
    P3 = P2;  V3 = V2;  T3i = T2;  dKEt = 0;  wi = 0;  wa = 0;  T3 = T2;
end
W = md*wa;

P = [P1 P2 P3];   T = [T1 T2 T3];   V = [V1 V2 V3];
rho = P./(R*T);                           % kg/m^3
A   = md./(rho.*V);                       % m^2
D   = sqrt(4*A/pi);                       % m (equivalent circular diameter)
h   = cp*T;                               % enthalpy (zero at 0 K) [kJ/kg]

%% SYSTEM RESULTS
if tOn
    Wideal = md*( cp*(T1 - T1*(P3/P1)^n) + (V1^2 - V3^2)/2000 );
    if Wideal > 0, etaOv = W/Wideal; else, etaOv = NaN; end
    perfEff = etaOv;
else
    Wideal = 0;  etaOv = NaN;
    if nOn && dKEi > 0, perfEff = dKE/dKEi; else, perfEff = NaN; end
end

Ein   = md*(cp*T1 + V1^2/2000);           % inlet total energy flow  [kW]
Eout  = md*(cp*T3 + V3^2/2000);           % exit total energy flow  [kW]
resid = Ein - Eout - W;                   % energy-balance  [kW]
mchk  = rho.*A.*V;                        % mass flow check

%% DESIGN LIMITS
steamBad = false;  Tsat = zeros(1,3);
if valid
    if V2 > 600
        base = T1 - (600^2 - V1^2)/(2000*p.etaN*cp);
        if nOn && base > 0
            fix = sprintf('Raise the nozzle exit pressure P2 to at least about %.0f kPa (smaller pressure drop), or lower P1.', P1*(base/T1)^(1/n));
        else
            fix = 'Raise the nozzle exit pressure P2 (smaller pressure drop) or lower P1.';
        end
        issues(end+1) = mkIssue('warning','V2_HIGH','Nozzle jet velocity is above the design limit', ...
            sprintf('V2 = %.0f m/s; the assumed limit is 600 m/s.',V2), ...
            ['Very fast jets cause erosion and vibration of the turbine blades, large friction losses in a real nozzle, ' ...
             'and enormous blade stresses. The efficiency you entered would not be achievable at this speed.'], fix);
    end
    if tOn && T2 > 1100
        fac = T2/T1;
        issues(end+1) = mkIssue('warning','T_INLET_HIGH','Turbine inlet temperature is above the material limit', ...
            sprintf('Turbine inlet temperature = %.0f K; the assumed limit is 1100 K.',T2), ...
            'Turbine blades lose strength and creep (slowly stretch and crack) when they run hotter than their material limit, shortening their life or causing failure.', ...
            sprintf('Lower the inlet temperature T1 to below about %.0f K, or add more expansion in the nozzle so the gas cools before the turbine.',1100/fac));
    end
    if strcmp(p.gas,'Steam')
        Tsat = 1810.94./(8.14019 - log10(P*7.50062)) - 244.485 + 273.15;   % Antoine fit, K
        idx = find(T < Tsat,1);
        if ~isempty(idx)
            steamBad = true;
            issues(end+1) = mkIssue('warning','STEAM_CONDENSES','Steam would condense at this operating point', ...
                sprintf('At station %d the temperature is %.0f K, below the saturation temperature of about %.0f K at %.1f kPa.',idx,T(idx),Tsat(idx),P(idx)), ...
                ['Real steam would partly turn to liquid droplets there. Droplets erode turbine blades and the ideal-gas model used here ' ...
                 'is no longer valid, so the numbers are not trustworthy.'], ...
                sprintf('Raise the inlet temperature T1 by roughly %.0f K, or reduce the pressure drops (raise P3 or P2) so the steam stays superheated.',Tsat(idx)-T(idx)));
        end
    end
    if min(T) < 200
        issues(end+1) = mkIssue('warning','T_LOW','Gas temperature is extremely low', ...
            sprintf('The minimum temperature in the system is %.0f K.',min(T)), ...
            'At very low temperatures real gases condense or deviate from the ideal-gas, constant-specific-heat model, so the results become unreliable.', ...
            'Raise the inlet temperature T1 or reduce the pressure drops so the gas does not cool so much.');
    end
    if tOn && P3 < 101.325
        issues(end+1) = mkIssue('warning','VACUUM_EXHAUST','Exhaust pressure is below atmospheric pressure', ...
            sprintf('P3 = %.1f kPa; atmospheric pressure is 101.3 kPa.',P3), ...
            ['A turbine that simply exhausts to the atmosphere cannot reach a pressure below about 101.3 kPa. Going lower needs a condenser or vacuum pump, ' ...
             'which costs extra power and is not part of this model, so the extra work shown is not free.'], ...
            'Raise P3 to at least 101.3 kPa, or treat this case as a condenser-type (vacuum) turbine and account for the vacuum equipment separately.');
    end
    if tOn && P2/P3 > 10
        issues(end+1) = mkIssue('warning','PR_HIGH','Single-stage turbine pressure ratio is very large', ...
            sprintf('P2/P3 = %.1f; single-stage turbines are normally kept below about 10.',P2/P3), ...
            ['At such a large pressure ratio the gas speeds and temperature drops across one stage become extreme, blade stresses and losses rise sharply, ' ...
             'and the constant efficiency you entered would not be achievable. Real machines split the expansion over several stages.'], ...
            sprintf('Raise P3 above about %.0f kPa or lower the turbine inlet pressure, or imagine several stages in series.',P2/10));
    end
    dmin = min(D);  dmax = max(D);
    if dmin < 0.01 || dmax > 2
        if dmin < 0.01, [~,ix] = min(D); what = 'smaller than 1 cm'; else, [~,ix] = max(D); what = 'larger than 2 m'; end
        issues(end+1) = mkIssue('warning','DUCT_SIZE','Flow passage size is unrealistic', ...
            sprintf('At station %d the flow passage diameter would be %.1f cm (%s).',ix,100*D(ix),what), ...
            ['The required flow area follows from mass conservation (A = mdot / (density x velocity)). A passage this small cannot be manufactured or would clog and suffer huge friction; ' ...
             'one this large would be impractical and heavy.'], ...
            'Change the mass flow or the velocity at that station (a higher velocity shrinks the area, a lower velocity enlarges it).');
    end
    if nOn && p.etaN > 0.98
        issues(end+1) = mkIssue('warning','ETAN_HIGH','Nozzle efficiency is unrealistically high', ...
            sprintf('Nozzle efficiency = %.3f.',p.etaN), ...
            'No real nozzle is loss-free. Friction in the boundary layer limits good nozzles to roughly 0.90 to 0.98.', ...
            'Use an efficiency of 0.98 or lower for a realistic nozzle.');
    end
    if tOn && p.etaT > 0.95
        issues(end+1) = mkIssue('warning','ETAT_HIGH','Turbine efficiency is unrealistically high', ...
            sprintf('Turbine efficiency = %.3f.',p.etaT), ...
            'Real single-stage turbines lose energy to friction, leakage and turbulence and typically reach only about 0.70 to 0.92.', ...
            'Use an efficiency of 0.95 or lower (0.70 to 0.90 is typical).');
    end
end

%% LIMIT TABLE (shown on Warnings & Advice tab)
lim = struct('name',{},'value',{},'limit',{},'ok',{},'kind',{});
lim = addLim(lim,'Pressures fall along the flow',sprintf('%.0f &gt; %.0f &gt; %.0f kPa',P1,P2,P3),'P<sub>1</sub> &gt; P<sub>2</sub> &gt; P<sub>3</sub>',orderOK,'Hard limit');
if tOn
    lim = addLim(lim,'Turbine work is positive',sprintf('%.1f kJ/kg',wa),'&ge; 0',wa >= 0 && T3raw > 0,'Hard limit');
end
lim = addLim(lim,'Jet velocity V<sub>2</sub>',sprintf('%.0f m/s',V2),'&le; 600 m/s',V2 <= 600,'Design limit');
if tOn
    lim = addLim(lim,'Turbine inlet temperature',sprintf('%.0f K',T2),'&le; 1100 K',T2 <= 1100,'Design limit');
    lim = addLim(lim,'Exhaust pressure',sprintf('%.1f kPa',P3),'&ge; 101.3 kPa',P3 >= 101.325,'Design limit');
    lim = addLim(lim,'Turbine pressure ratio P<sub>2</sub>/P<sub>3</sub>',sprintf('%.1f',P2/P3),'&le; 10',P2/P3 <= 10,'Design limit');
    lim = addLim(lim,'Turbine efficiency',sprintf('%.3f',p.etaT),'&le; 0.95',p.etaT <= 0.95,'Design limit');
end
if nOn
    lim = addLim(lim,'Nozzle efficiency',sprintf('%.3f',p.etaN),'&le; 0.98',p.etaN <= 0.98,'Design limit');
end
lim = addLim(lim,'Lowest gas temperature',sprintf('%.0f K',min(T)),'&ge; 200 K',min(T) >= 200,'Design limit');
lim = addLim(lim,'Flow passage diameters',sprintf('%.1f to %.1f cm',100*min(D),100*max(D)),'1 cm to 2 m',min(D) >= 0.01 && max(D) <= 2,'Design limit');
if strcmp(p.gas,'Steam')
    lim = addLim(lim,'Steam stays superheated','all stations','no condensation',~steamBad,'Design limit');
end

msgs = cell(1,numel(issues));
for i = 1:numel(issues)
    if strcmp(issues(i).sev,'error'), pre = 'INVALID: '; else, pre = 'WARNING: '; end
    msgs{i} = [pre issues(i).title '. ' issues(i).detail];
end

out.valid    = valid;
out.warnings = msgs;
out.issues   = issues;
out.limits   = lim;
out.p = p;  out.gas = g;  out.mdot = md;
out.P = P;  out.T = T;  out.V = V;  out.rho = rho;  out.A = A;  out.D = D;
out.h = h;

out.N  = struct('T2i',T2i,'dKEi',dKEi,'dKE',dKE,...
                'KEpower',md*dKE,'areaRatio',A(2)/A(1));
out.Tb = struct('T3i',T3i,'wi',wi,'wa',wa,'dKEin',dKEt,'W',W);
out.sys = struct('W',W,'Wideal',Wideal,'etaOv',etaOv,'perfEff',perfEff, ...
                 'Ein',Ein,'Eout',Eout,'resid',resid, ...
                 'residPct',100*abs(resid)/max(abs(Ein),eps), ...
                 'massErr',max(abs(mchk - md))/md, ...
                 'KEgain',md*dKE,'KE2',V2^2/2000,'KE3',V3^2/2000, ...
                 'Vdot1',md/rho(1),'Vdot3',md/rho(3));
end

function s = mkIssue(sev,code,title,detail,consequence,fix)
s = struct('sev',sev,'code',code,'title',title,'detail',detail,'consequence',consequence,'fix',fix);
end

function lim = addLim(lim,name,value,limit,ok,kind)
lim(end+1) = struct('name',name,'value',value,'limit',limit,'ok',logical(ok),'kind',kind);
end
