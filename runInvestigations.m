function runInvestigations()
%RUNINVESTIGATIONS  Generates five studies for the report.
%   Each study opens one figure. Uses the same solver as the app.

base = struct('gas','Air','P1',1000,'T1',700,'V1',20,'mdot',1,'P2',600, ...
              'etaN',0.92,'P3',120,'V3',30,'etaT',0.85,'nozzleOn',true,'turbineOn',true);
ev = @(q) solveNozzleTurbine(q);

%% Investigation 1: turbine exit pressure and turbine efficiency
figure('Name','Investigation 1','Color','w'); hold on; grid on
for eT = [0.70 0.85 1.00]
    P3 = linspace(30,550,100); W = nan(size(P3));
    for i = 1:numel(P3), q = base; q.etaT = eT; q.P3 = P3(i); o = ev(q); if o.valid, W(i) = o.sys.W; end, end
    plot(P3,W,'LineWidth',2,'DisplayName',sprintf('\\eta_T = %.2f',eT));
end
xlabel('Turbine exit pressure P_3 [kPa]'); ylabel('Shaft power [kW]');
title('Investigation 1: power vs. turbine back-pressure'); legend show

%% Investigation 2: nozzle exit pressure -> jet velocity and temperature drop
figure('Name','Investigation 2','Color','w');
P2 = linspace(250,950,100); V2 = zeros(3,100); T2 = V2; k = 0;
for eN = [0.80 0.92 1.00]
    k = k + 1;
    for i = 1:100, q = base; q.etaN = eN; q.P2 = P2(i); q.turbineOn = false; o = ev(q); V2(k,i) = o.V(2); T2(k,i) = o.T(2); end
end
subplot(1,2,1); plot(P2,V2','LineWidth',2); grid on; xlabel('P_2 [kPa]'); ylabel('V_2 [m/s]'); title('Jet velocity');
legend('\eta_N=0.80','\eta_N=0.92','\eta_N=1.00');
subplot(1,2,2); plot(P2,T2','LineWidth',2); grid on;
xlabel('P_2 [kPa]'); ylabel('T_2 [K]'); title('Nozzle exit temperature');
sgtitle('\bfInvestigation 2: nozzle expansion\rm','FontSize',11);

%% Investigation 3: how the pressure drop is split between nozzle and turbine
figure('Name','Investigation 3','Color','w');
P2 = linspace(200,990,120); Wn = nan(size(P2)); Ef = Wn; V2 = Wn;
for i = 1:numel(P2), q = base; q.P2 = P2(i); o = ev(q); if o.valid, Wn(i) = o.sys.W; Ef(i) = 100*o.sys.etaOv; V2(i) = o.V(2); end, end
q = base; q.nozzleOn = false; ob = ev(q);
yyaxis left;  plot(P2,Wn,'LineWidth',2); hold on; yline(ob.sys.W,'--','Nozzle bypassed'); ylabel('Shaft power [kW]');
yyaxis right; plot(P2,Ef,'LineWidth',2); ylabel('Overall efficiency [%]');
xlabel('Nozzle exit pressure P_2 [kPa]'); grid on;
title('Investigation 3: nozzle ON (varying P_2) vs. nozzle bypassed');

%% Investigation 4: inlet temperature and mass flow
figure('Name','Investigation 4','Color','w'); hold on; grid on
T1 = linspace(400,1100,80);
for md = [0.5 1 2]
    W = zeros(size(T1));
    for i = 1:numel(T1), q = base; q.T1 = T1(i); q.mdot = md; W(i) = ev(q).sys.W; end
    plot(T1,W,'LineWidth',2,'DisplayName',sprintf('mdot = %.1f kg/s',md));
end
xlabel('Inlet temperature T_1 [K]'); ylabel('Shaft power [kW]');
title('Investigation 4: inlet temperature and mass flow'); legend('Location','northwest')

%% Investigation 5: overall efficiency vs. component efficiencies
figure('Name','Investigation 5','Color','w');
eN = linspace(0.6,1,41); eT = linspace(0.6,1,41); S = zeros(41);
for i = 1:41, for j = 1:41, q = base; q.etaN = eN(i); q.etaT = eT(j); S(i,j) = 100*ev(q).sys.etaOv; end, end
contourf(eT,eN,S,15); colorbar; xlabel('Turbine efficiency \eta_T'); ylabel('Nozzle efficiency \eta_N');
title('Investigation 5: overall efficiency [%]');
end
