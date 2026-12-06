function results = runValidation()
%RUNVALIDATION  Quantitative validation of the nozzle + turbine model.
%   Run from the MATLAB command window:   results = runValidation;
%   Prints a PASS/FAIL table for the report.

rng(1); %random sampling
base = struct('gas','Air','P1',1000,'T1',700,'V1',20,'mdot',1,'P2',600, ...
              'etaN',0.92,'P3',120,'V3',30,'etaT',0.85,'nozzleOn',true,'turbineOn',true);
gases = {'Air','Steam','Nitrogen','Carbon Dioxide','Helium'};
tests = {};  % {name, value, tolerance, pass}

%% 1. Random operating points: mass, energy, second-law
N = 2000;  maxMass = 0;  maxEn = 0;  nValid = 0;
for i = 1:N
    q = base;
    q.gas  = gases{randi(numel(gases))};
    q.P1   = 200 + 2800*rand;   q.T1 = 250 + 950*rand;   q.V1 = 1 + 149*rand;
    q.mdot = 0.1 + 4.9*rand;    q.etaN = 0.5 + 0.5*rand; q.etaT = 0.5 + 0.5*rand;
    q.P2   = q.P1*(0.2 + 0.75*rand);
    q.P3   = q.P2*(0.1 + 0.85*rand);
    q.V3   = 1 + 150*rand;
    q.nozzleOn = rand > 0.2;  q.turbineOn = rand > 0.2;
    o = solveNozzleTurbine(q);
    if ~o.valid, continue; end
    if any(o.T <= 1.0001), continue; end
    nValid = nValid + 1;
    maxMass = max(maxMass, o.sys.massErr);
    maxEn   = max(maxEn,   o.sys.residPct);
end
tests(end+1,:) = {sprintf('Mass conservation, max |rho*A*V - mdot|/mdot over %d cases',nValid), maxMass, 1e-12, maxMass < 1e-12};
tests(end+1,:) = {'Energy balance, max |Ein - Eout - W|/Ein [%]', maxEn, 1e-9, maxEn < 1e-9};

%% 2. Ideal limit (etaN = etaT = 1): overall efficiency must equal 1
q = base;  q.etaN = 1;  q.etaT = 1;
o = solveNozzleTurbine(q);
tests(end+1,:) = {'Ideal limit: |overall efficiency - 1|', abs(o.sys.etaOv-1), 1e-12, abs(o.sys.etaOv-1) < 1e-12};

%% 3. Independent numerical check of the ideal enthalpy drop: dh = integral(v dP)
g = gasProperties('Air');  q = base;
v1 = g.R*q.T1/q.P1;
dh_num = integral(@(P) v1*(q.P1./P).^(1/g.k), q.P2, q.P1);      % kJ/kg
dh_ana = g.cp*q.T1*(1 - (q.P2/q.P1)^((g.k-1)/g.k));
tests(end+1,:) = {'Numerical integral of v dP vs closed-form ideal dh [kJ/kg]', abs(dh_num-dh_ana), 1e-8, abs(dh_num-dh_ana) < 1e-8};

%% 4. Nozzle with etaN = 1: kinetic energy gain must equal the enthalpy drop
q = base;  q.etaN = 1;  q.turbineOn = false;
o = solveNozzleTurbine(q);
dKE_check = (o.V(2)^2 - o.V(1)^2)/2000;  dh_check = g.cp*(o.T(1) - o.T(2));
tests(end+1,:) = {'Nozzle: |KE gain - enthalpy drop| [kJ/kg]', abs(dKE_check-dh_check), 1e-9, abs(dKE_check-dh_check) < 1e-9};

%% 5. Limiting case: P2 -> P1 gives no acceleration
q = base;  q.P2 = q.P1*(1-1e-9);  q.turbineOn = false;
o = solveNozzleTurbine(q);
tests(end+1,:) = {'P2 -> P1: |V2 - V1| [m/s]', abs(o.V(2)-q.V1), 1e-3, abs(o.V(2)-q.V1) < 1e-3};

%% 6. Total-temperature energy check (independent formulation)
q = base;  o = solveNozzleTurbine(q);
T0 = o.T + o.V.^2/(2000*o.gas.cp);
T03_from_W = T0(1) - o.sys.W/(o.mdot*o.gas.cp);
tests(end+1,:) = {'Total-temperature balance |T03 - (T01 - W/(mdot cp))| [K]', abs(T0(3)-T03_from_W), 1e-10, abs(T0(3)-T03_from_W) < 1e-10};

%% 7. Closed-form model: no iterative solver -> no solver-tolerance sensitivity.
P2v = linspace(300,900,601);  Wv = zeros(size(P2v));
for i = 1:numel(P2v), q = base; q.P2 = P2v(i); Wv(i) = solveNozzleTurbine(q).sys.W; end
maxJump = max(abs(diff(Wv)));
tests(end+1,:) = {'Continuity: largest power step for dP2 = 1 kPa [kW]', maxJump, 1, maxJump < 1};

%% Print
fprintf('\n=========== NOZZLE + TURBINE MODEL VALIDATION ===========\n');
for i = 1:size(tests,1)
    if tests{i,4}, tag = 'PASS'; else, tag = 'FAIL'; end
    fprintf('[%s] %-78s value = %-10.3g tol = %.1g\n', tag, tests{i,1}, tests{i,2}, tests{i,3});
end
fprintf('=========================================================\n');
fprintf('%d of %d checks passed.\n\n', sum([tests{:,4}]), size(tests,1));
results = cell2table(tests,'VariableNames',{'Check','Value','Tolerance','Pass'});
end
