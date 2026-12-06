classdef NozzleTurbineLab < matlab.apps.AppBase
% NOZZLETURBINELAB  Virtual Thermodynamics Laboratory: Nozzle + Turbine (SSSF)
%
%   Run with:   NozzleTurbineLab
%
%   These files must be on the same MATLAB path as NozzleTurbineLab.m in
%   order for the app to run:
%       gasProperties.m, solveNozzleTurbine.m
%
%   The files runInvestigations.m and runValidation.m are separate files
%   used to generate data tables and plots in the technical report.

    %% PROPERTIES
    properties (Access = public)
        UIFigure
    end

    properties (Access = private)
        Panels   = struct()
        Axes     = struct()
        Ctl      = struct()
        Params   = struct()
        Out      = struct()
        Sch      = struct()
        H        = struct()
        Base     = struct()
        Hist     = struct('p',{},'out',{},'t',{})
        SelHist  = 0
        FlowProp = 'Temperature'
        Flow     = struct()
        Prof     = struct()
        AnimTimer
        Mission  = struct('idx',1,'attempts',0)
        Missions
    end

    properties (Constant, Access = private)
        ParamSpecs = { ...
            'P1',   'Inlet pressure P1',          'kPa',  200, 3000, 1000, '%.1f'; ...
            'T1',   'Inlet temperature T1',       'K',    250, 1200,  700, '%.1f'; ...
            'V1',   'Inlet velocity V1',          'm/s',    1,  150,   20, '%.1f'; ...
            'mdot', 'Mass flow rate',             'kg/s', 0.1,    5,    1, '%.3f'; ...
            'P2',   'Nozzle exit pressure P2',    'kPa',   50, 2900,  600, '%.1f'; ...
            'etaN', 'Nozzle efficiency',          '-',    0.5,    1, 0.92, '%.3f'; ...
            'P3',   'Turbine exit pressure P3',   'kPa',   20, 2000,  120, '%.1f'; ...
            'V3',   'Turbine exit velocity V3',   'm/s',    1,  300,   30, '%.1f'; ...
            'etaT', 'Turbine efficiency',    '-',    0.5,    1, 0.85, '%.3f'};
        GasList = {'Air','Steam','Nitrogen','Carbon Dioxide','Helium'};
        WRef = 500;     % shaft power [kW] at which the rotor and generator animation reach full scale
    end

    %% APP FOUNDATION
    methods (Access = public)
        function app = NozzleTurbineLab
            createComponents(app)
            registerApp(app, app.UIFigure)
            runStartupFcn(app, @startupFcn)
            if nargout == 0
                clear app
            end
        end

        function delete(app)
            stopTimer(app);
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
                delete(app.UIFigure)
            end
        end
    end

    %% STARTUP CONDITIONS
    methods (Access = private)
        function startupFcn(app)
            d = app.defaultParams();
            app.Params.sim     = d;
            app.Params.mission = d;
            app.Params.cmpA    = d;
            B = d;  B.nozzleOn = false; % Case B starts with nozzle bypassed
            app.Params.cmpB    = B;
            app.Missions = app.buildMissions();

            ctxs = {'sim','mission','cmpA','cmpB'};
            for i = 1:numel(ctxs)
                app.setCtlValues(ctxs{i});
                app.Out.(ctxs{i}) = solveNozzleTurbine(app.Params.(ctxs{i}));
            end
            app.setBase('sim');
            app.recordHistory();
            app.H.sim.explain.HTMLSource     = NozzleTurbineLab.placeholderHtml();
            app.H.mission.explain.HTMLSource = NozzleTurbineLab.placeholderHtml();
            app.H.mission.list.Items = {app.Missions.name};
            app.loadMission(1);
            app.Out.menu = solveNozzleTurbine(d);
            app.drawSchematic('menu', app.Out.menu);

            app.AnimTimer = timer('ExecutionMode','fixedSpacing','Period',0.06, ...
                'BusyMode','drop','Name','NTLabAnim','TimerFcn',@(~,~) app.animTick());
            start(app.AnimTimer);
            app.showPanel('menu');
            app.UIFigure.Visible = 'on';
        end

        function stopTimer(app)
            if ~isempty(app.AnimTimer) && isvalid(app.AnimTimer)
                stop(app.AnimTimer);
                delete(app.AnimTimer);
            end
        end

        function d = defaultParams(app)
            d = struct('gas','Air','nozzleOn',true,'turbineOn',true);
            for i = 1:size(app.ParamSpecs,1)
                d.(app.ParamSpecs{i,1}) = app.ParamSpecs{i,6};
            end
        end
    end

    %% COMPONENT CREATION
    methods (Access = private)
        function createComponents(app)
            scr = get(groot,'ScreenSize');
            W  = min(1400, scr(3)-20);
            Hh = min(820,  scr(4)-90);
            app.UIFigure = uifigure('Visible','off', ...
                'Position',[max(1,(scr(3)-W)/2) max(40,(scr(4)-Hh)/2) W Hh], ...
                'Name','Virtual Thermodynamics Lab - Nozzle + Turbine', ...
                'Color',[0.62 0.69 0.81],'AutoResizeChildren','off', ...
                'CloseRequestFcn',@(~,~) delete(app));
            names = {'menu','sim','mission','compare','theory'};
            for i = 1:numel(names)
                app.Panels.(names{i}) = uipanel(app.UIFigure,'Position',[1 1 W Hh], ...
                    'BorderType','none','Scrollable','on','AutoResizeChildren','off', ...
                    'BackgroundColor',[0.62 0.69 0.81],'Visible','off');
            end
            app.buildMenu();
            app.buildSim();
            app.buildMission();
            app.buildCompare();
            app.buildTheory();
            app.tintContainers();
        end

        function tintContainers(app)
            pages = struct2cell(app.Panels);
            ps = findall(app.UIFigure,'-isa','matlab.ui.container.Panel');
            for i = 1:numel(ps)
                isPage = false;
                for k = 1:numel(pages), if ps(i) == pages{k}, isPage = true; end, end
                if ~isPage, ps(i).BackgroundColor = [0.76 0.82 0.90]; end
            end
            tb = findall(app.UIFigure,'-isa','matlab.ui.container.Tab');
            for i = 1:numel(tb), tb(i).BackgroundColor = [0.76 0.82 0.90]; end
        end

        function addHeader(app, pn, txt)
            uilabel(pn,'Text',txt,'Position',[10 762 1000 32],'FontSize',22,'FontWeight','bold', ...
                'FontColor',[0.04 0.10 0.25]);
            uibutton(pn,'push','Text','Main Menu','Position',[1285 765 105 28], ...
                'ButtonPushedFcn',@(~,~) app.showPanel('menu'));
        end

        function ax = makeAxes(~, parent, pos)
            ax = uiaxes(parent,'Position',pos,'FontSize',10);
            ax.Toolbar.Visible = 'off';
            disableDefaultInteractivity(ax);
        end

        %% Main Menu
        function buildMenu(app)
            pn = app.Panels.menu;
            uilabel(pn,'Text','VIRTUAL THERMODYNAMICS LABORATORY (AME 310)','Position',[0 710 1400 60], ...
                'FontSize',34,'FontWeight','bold','HorizontalAlignment','center','FontColor',[0.04 0.10 0.25]);
            uilabel(pn,'Text','Two steady-flow devices in series: NOZZLE + TURBINE', ...
                'Position',[0 670 1400 30],'FontSize',18,'HorizontalAlignment','center','FontColor',[0.12 0.14 0.20]);
            lbl  = {'Open Simulator (Free Play)','Mission Mode','Comparison Mode','Theory & Calculations'};
            tgt  = {'sim','mission','compare','theory'};
            cols = {[0.20 0.55 0.85],[0.90 0.50 0.15],[0.30 0.65 0.40],[0.55 0.40 0.75]};
            for i = 1:4
                uibutton(pn,'push','Text',lbl{i},'Position',[90 560-95*(i-1) 380 70], ...
                    'FontSize',20,'FontWeight','bold','BackgroundColor',cols{i},'FontColor','w', ...
                    'ButtonPushedFcn',@(~,~) app.showPanel(tgt{i}));
            end
            app.Axes.menu = app.makeAxes(pn,[520 230 820 380]);
            uilabel(pn,'Text',['The nozzle converts enthalpy into kinetic energy; the turbine converts the ' ...
                'stream''s enthalpy + kinetic energy into shaft work.'], ...
                'Position',[90 150 1250 26],'FontSize',15,'FontColor',[0.12 0.14 0.20]);
            uilabel(pn,'Text','Model: ideal gas, constant specific heats, adiabatic, steady state steady flow.', ...
                'Position',[90 120 1250 26],'FontSize',15,'FontColor',[0.12 0.14 0.20]);
        end

        %% Free Play Simulator
        function buildSim(app)
            pn = app.Panels.sim;
            app.addHeader(pn,'Simulator - Nozzle + Turbine (Free Play)');
            uilabel(pn,'Text','Flow Display:','Position',[735 767 85 22],'FontWeight','bold');
            cp = uipanel(pn,'Title','Operating Controls','Position',[10 10 330 745],'FontWeight','bold');
            h = struct();
            uibutton(cp,'push','Text','Reset Defaults','Position',[12 690 150 28], ...
                'ButtonPushedFcn',@(~,~) app.resetSim());
            app.createContextControls(cp,'sim',684);
            h.lamp   = uilamp(cp,'Position',[14 38 22 22],'Color',[0.2 0.75 0.3]);
            h.status = uilabel(cp,'Text','','Position',[44 22 275 52],'FontWeight','bold','WordWrap','on');

            app.Axes.sim = app.makeAxes(pn,[350 440 700 315]);
            tg = uitabgroup(pn,'Position',[350 10 700 425], ...
                'SelectionChangedFcn',@(~,~) app.onTabChange('sim'));
            h.tg = tg;
            t1 = uitab(tg,'Title','Station Data');
            h.tabFlow = uitab(tg,'Title','Flow Profiles');
            h.tabExplain = uitab(tg,'Title','Summary of Changes');
            h.tabWarn    = uitab(tg,'Title','Warnings & Advice');
            t4 = uitab(tg,'Title','Experiment History');
            h.tbl = uitable(t1,'Position',[5 285 686 105],'ColumnName', ...
                {'Station','P [kPa]','T [K]','V [m/s]','rho [kg/m3]','A [cm2]','D [cm]'}, ...
                'ColumnWidth',{190,80,80,80,100,90,80},'RowName',{},'FontSize',12);
            h.axP = app.makeAxes(t1,[5 5 225 270]);
            h.axT = app.makeAxes(t1,[237 5 225 270]);
            h.axV = app.makeAxes(t1,[469 5 222 270]);
            h.flowDD = uidropdown(pn,'Items',{'Temperature','Pressure','Density'},'Value','Temperature','Position',[825 766 170 24], ...
                'ValueChangedFcn',@(src,~) app.onFlowProp(src.Value));
            app.Prof.sim = app.makeProfileSet(h.tabFlow,[0.10 0.40 0.80],{'Current'});
            h.explain  = uihtml(h.tabExplain,'Position',[2 2 692 388],'HTMLSource','<html></html>');
            h.warnHtml = uihtml(h.tabWarn,'Position',[2 2 692 388],'HTMLSource','<html></html>');
            eg = char(951);
            h.hist = uitable(t4,'Position',[5 45 686 345],'RowName',{},'FontSize',12, ...
                'ColumnName',{'#','Time','Fluid','Nozzle','Turbine','P1 [kPa]','T1 [K]','V1 [m/s]','mdot [kg/s]','P2 [kPa]',[eg 'N'],'P3 [kPa]','V3 [m/s]',[eg 'T'], ...
                              'KE Gain [kJ/kg]','V2 [m/s]','T2 [K]','Actual Work [kJ/kg]','T3 [K]','Power [kW]','Ideal Power [kW]','Overall Eff. [%]'}, ...
                'ColumnWidth',{35,75,115,65,70,80,70,75,85,80,60,80,75,60,105,75,70,125,70,85,115,115}, ...
                'CellSelectionCallback',@(~,evt) app.onHistSelect(evt));
            addStyle(h.hist,uistyle('HorizontalAlignment','center'));
            uibutton(t4,'push','Text','Restore Selected','Position',[5 8 120 28],'ButtonPushedFcn',@(~,~) app.histRestore());
            uibutton(t4,'push','Text','Send to Case A','Position',[130 8 110 28],'ButtonPushedFcn',@(~,~) app.histSend('cmpA'));
            uibutton(t4,'push','Text','Send to Case B','Position',[245 8 110 28],'ButtonPushedFcn',@(~,~) app.histSend('cmpB'));
            uibutton(t4,'push','Text','Export CSV','Position',[360 8 100 28],'ButtonPushedFcn',@(~,~) app.histExport());
            uibutton(t4,'push','Text','Clear History','Position',[465 8 110 28],'ButtonPushedFcn',@(~,~) app.histClear());

            rp = uipanel(pn,'Title','Performance Report','Position',[1060 10 330 745],'FontWeight','bold');
            h.report = uihtml(rp,'Position',[3 3 322 705],'HTMLSource','<html></html>');
            app.H.sim = h;
        end

        %% Mission Mode
        function buildMission(app)
            pn = app.Panels.mission;
            app.addHeader(pn,'Mission Mode');
            h = struct();
            uilabel(pn,'Text','Select Mission','Position',[10 725 320 22],'FontWeight','bold','FontSize',14);
            h.list = uilistbox(pn,'Items',{'-'},'Position',[10 570 330 152],'FontSize',14, ...
                'ValueChangedFcn',@(src,~) app.onMissionSelect(src));
            uilabel(pn,'Text','Objective','Position',[10 545 320 22],'FontWeight','bold','FontSize',14);
            h.brief = uitextarea(pn,'Position',[10 300 330 242],'Editable','off','FontSize',12);
            uibutton(pn,'push','Text','Reset Mission','Position',[10 262 150 30], ...
                'ButtonPushedFcn',@(~,~) app.loadMission(app.Mission.idx));
            uibutton(pn,'push','Text','Submit for Evaluation','Position',[170 262 170 30],'FontWeight','bold', ...
                'BackgroundColor',[0.20 0.55 0.85],'FontColor','w','ButtonPushedFcn',@(~,~) app.submitMission());
            h.attempts = uilabel(pn,'Text','Attempts: 0','Position',[10 230 320 22]);
            h.lamp   = uilamp(pn,'Position',[12 198 22 22],'Color',[0.85 0.1 0.1]);
            h.status = uilabel(pn,'Text','','Position',[42 198 300 22],'FontWeight','bold');

            cp = uipanel(pn,'Title','Available Controls', ...
                'Position',[350 10 330 745],'FontWeight','bold');
            app.createContextControls(cp,'mission',712);
            app.Axes.mission = app.makeAxes(pn,[690 470 700 285]);
            uilabel(pn,'Text','Live Objective Check','Position',[690 440 300 22],'FontWeight','bold','FontSize',14);
            h.tbl = uitable(pn,'Position',[690 250 700 188],'RowName',{}, ...
                'ColumnName',{'Objective','Target','Actual','Status'},'ColumnWidth',{250,200,160,80});
            tg = uitabgroup(pn,'Position',[690 10 700 232],'SelectionChangedFcn',@(~,~) app.onTabChange('mission'));
            h.tg = tg;
            tf = uitab(tg,'Title','Performance Feedback');
            h.tabExplain = uitab(tg,'Title','Summary of Changes');
            h.tabWarn    = uitab(tg,'Title','Warnings & Advice');
            h.feedback = uitextarea(tf,'Position',[4 4 690 170],'Editable','off','FontName','Courier New','FontSize',11);
            h.explain  = uihtml(h.tabExplain,'Position',[2 2 694 176],'HTMLSource','<html></html>');
            h.warnHtml = uihtml(h.tabWarn,'Position',[2 2 694 176],'HTMLSource','<html></html>');
            app.H.mission = h;
        end

        %% Comparison Mode
        function buildCompare(app)
            pn = app.Panels.compare;
            app.addHeader(pn,'Comparison Mode - Case A vs. Case B');
            h = struct();
            uilabel(pn,'Text','Flow Display:','Position',[735 767 85 22],'FontWeight','bold');
            h.flowDD = uidropdown(pn,'Items',{'Temperature','Pressure','Density'},'Value','Temperature','Position',[825 766 170 24], ...
                'ValueChangedFcn',@(src,~) app.onFlowProp(src.Value));
            pa = uipanel(pn,'Title','Case A','Position',[10 10 330 745],'FontWeight','bold');
            pb = uipanel(pn,'Title','Case B','Position',[350 10 330 745],'FontWeight','bold');
            app.createContextControls(pa,'cmpA',712);
            app.createContextControls(pb,'cmpB',712);
            uibutton(pa,'push','Text','Copy A -> B','Position',[12 70 140 28],'ButtonPushedFcn',@(~,~) app.copyCase('cmpA','cmpB'));
            uibutton(pb,'push','Text','Copy B -> A','Position',[12 70 140 28],'ButtonPushedFcn',@(~,~) app.copyCase('cmpB','cmpA'));
            h.statA = uilabel(pa,'Text','','Position',[12 4 300 60],'WordWrap','on','VerticalAlignment','top');
            h.statB = uilabel(pb,'Text','','Position',[12 4 300 60],'WordWrap','on','VerticalAlignment','top');

            uilabel(pn,'Text','Case A','Position',[690 738 345 22],'FontWeight','bold','FontSize',14,'HorizontalAlignment','center');
            uilabel(pn,'Text','Case B','Position',[1045 738 345 22],'FontWeight','bold','FontSize',14,'HorizontalAlignment','center');
            app.Axes.cmpA = app.makeAxes(pn,[690 545 345 190]);
            app.Axes.cmpB = app.makeAxes(pn,[1045 545 345 190]);

            tg = uitabgroup(pn,'Position',[690 10 700 530]);
            t1 = uitab(tg,'Title','Comparison Summary');
            t2 = uitab(tg,'Title','Full Comparison Table');
            h.tabFlowC = uitab(tg,'Title','Flow Profiles');
            h.tgC = tg;
            app.Prof.cmp = app.makeProfileSet(h.tabFlowC,[0.12 0.35 0.80; 0.93 0.50 0.10],{'Case A','Case B'});
            h.summary = uihtml(t1,'Position',[2 200 692 296],'HTMLSource','<html></html>');
            h.ax1 = app.makeAxes(t1,[5 5 225 190]);
            h.ax2 = app.makeAxes(t1,[237 5 225 190]);
            h.ax3 = app.makeAxes(t1,[469 5 222 190]);
            h.tbl = uitable(t2,'Position',[4 4 688 492],'RowName',{},'FontSize',12, ...
                'ColumnName',{'Metric','Case A','Case B','B - A','Change'}, ...
                'ColumnWidth',{250,115,115,110,90});
            app.H.compare = h;
        end

        %% Theory/Live Calculator Page
        function buildTheory(app)
            pn = app.Panels.theory;
            app.addHeader(pn,'Theory & Live Thermodynamic Calculations');
            h = struct();
            uilabel(pn,'Text','Use settings from:','Position',[760 767 120 22],'FontWeight','bold');
            h.src = uidropdown(pn,'Items',{'Simulator','Mission','Case A','Case B'}, ...
                'ItemsData',{'sim','mission','cmpA','cmpB'},'Value','sim','Position',[885 766 130 24], ...
                'ValueChangedFcn',@(~,~) app.refreshTheory());
            uibutton(pn,'push','Text','Refresh','Position',[1025 766 90 24],'ButtonPushedFcn',@(~,~) app.refreshTheory());
            lp = uipanel(pn,'Title','Governing Equations and Modeling Assumptions','Position',[10 10 680 745],'FontWeight','bold');
            h.concept = uihtml(lp,'Position',[4 4 672 705],'HTMLSource','<html></html>');
            rp = uipanel(pn,'Title','Live Calculator','Position',[700 10 690 745],'FontWeight','bold');
            h.calc = uihtml(rp,'Position',[4 4 682 705],'HTMLSource','<html></html>');
            app.H.theory = h;
        end

        %% Parameter Controls (separate Inlet / Nozzle / Turbine sections)
        function createContextControls(app, parent, ctx, yTop)
            C = struct();
            pI = uipanel(parent,'Title','Inlet Conditions','Position',[6 yTop-240 318 240],'FontWeight','bold');
            uilabel(pI,'Text','Working Fluid','Position',[8 190 90 22]);
            C.gas = uidropdown(pI,'Items',app.GasList,'Value','Air','Position',[100 190 205 22], ...
                'ValueChangedFcn',@(src,~) app.onGas(ctx,src.Value));
            C = app.addSliders(C,pI,ctx,{'P1','T1','V1','mdot'},186);

            pN = uipanel(parent,'Title','Nozzle','Position',[6 yTop-240-6-152 318 152],'FontWeight','bold');
            C.nozzleSwitch = uibutton(pN,'state','Position',[8 98 300 26],'FontWeight','bold','FontColor','w', ...
                'ValueChangedFcn',@(src,~) app.onSwitch(ctx,'nozzleOn',src.Value,src));
            C = app.addSliders(C,pN,ctx,{'P2','etaN'},94);

            pT = uipanel(parent,'Title','Turbine','Position',[6 yTop-240-6-152-6-198 318 198],'FontWeight','bold');
            C.turbineSwitch = uibutton(pT,'state','Position',[8 144 300 26],'FontWeight','bold','FontColor','w', ...
                'ValueChangedFcn',@(src,~) app.onSwitch(ctx,'turbineOn',src.Value,src));
            C = app.addSliders(C,pT,ctx,{'P3','V3','etaT'},140);

            NozzleTurbineLab.styleToggle(C.nozzleSwitch,'Nozzle',true);
            NozzleTurbineLab.styleToggle(C.turbineSwitch,'Turbine',true);
            app.Ctl.(ctx) = C;
        end

        function C = addSliders(app, C, parent, ctx, keys, yStart)
            specs = app.ParamSpecs;
            for j = 1:numel(keys)
                key = keys{j};
                sp  = specs(strcmp(specs(:,1),key),:);
                y   = yStart - 46*j;
                lb = uilabel(parent,'Text',sprintf('%s [%s]',sp{2},sp{3}),'Position',[8 y+22 215 22]);
                ed = uieditfield(parent,'numeric','Position',[228 y+22 80 22],'Limits',[sp{4} sp{5}], ...
                    'Value',sp{6},'ValueDisplayFormat',sp{7}, ...
                    'ValueChangedFcn',@(src,~) app.onParam(ctx,key,src.Value,'edit'));
                sl = uislider(parent,'Position',[12 y+14 290 3],'Limits',[sp{4} sp{5}], ...
                    'Value',sp{6},'MajorTicks',[],'MinorTicks',[], ...
                    'ValueChangingFcn',@(src,evt) app.onParam(ctx,key,evt.Value,'drag'), ...
                    'ValueChangedFcn',@(src,~) app.onParam(ctx,key,src.Value,'slider'));
                C.(key) = struct('label',lb,'edit',ed,'slider',sl);
            end
        end

        function setCtlValues(app, ctx)
            p = app.Params.(ctx);  C = app.Ctl.(ctx);
            for i = 1:size(app.ParamSpecs,1)
                k = app.ParamSpecs{i,1};
                C.(k).edit.Value   = p.(k);
                C.(k).slider.Value = p.(k);
            end
            C.gas.Value = p.gas;
            NozzleTurbineLab.styleToggle(C.nozzleSwitch,'Nozzle',logical(p.nozzleOn));
            NozzleTurbineLab.styleToggle(C.turbineSwitch,'Turbine',logical(p.turbineOn));
        end
    end

    %% CALLBACKS
    methods (Access = private)
        function showPanel(app, name)
            f = fieldnames(app.Panels);
            for i = 1:numel(f)
                app.Panels.(f{i}).Visible = strcmp(f{i},name);
            end
            switch name
                case 'sim',     app.refresh('sim',false);
                case 'mission', app.refresh('mission',false);
                case 'compare', app.refresh('cmpA',false);
                case 'theory',  app.refreshTheory();
            end
        end

        function onParam(app, ctx, key, val, src)
            sp = app.ParamSpecs(strcmp(app.ParamSpecs(:,1),key),:);
            val = min(max(val, sp{4}), sp{5});
            app.Params.(ctx).(key) = val;
            c = app.Ctl.(ctx).(key);
            if strcmp(src,'edit')
                c.slider.Value = val;
            else
                c.edit.Value = val;
            end
            if strcmp(src,'drag')
                app.refresh(ctx,true);
            else
                app.refresh(ctx,false);
                app.settle(ctx,key);
            end
        end

        function onGas(app, ctx, val)
            app.Params.(ctx).gas = val;
            app.refresh(ctx,false);
            app.settle(ctx,'gas');
        end

        function onSwitch(app, ctx, field, val, btn)
            app.Params.(ctx).(field) = logical(val);
            if strcmp(field,'nozzleOn'), lbl = 'Nozzle'; else, lbl = 'Turbine'; end
            NozzleTurbineLab.styleToggle(btn,lbl,logical(val));
            app.refresh(ctx,false);
            app.settle(ctx,field);
        end

        function resetSim(app)
            app.Params.sim = app.defaultParams();
            app.setCtlValues('sim');
            app.refresh('sim',false);
            app.setBase('sim');
            app.H.sim.explain.HTMLSource = NozzleTurbineLab.messageHtml('All settings were reset to the default operating point.');
            app.recordHistory();
        end

        function copyCase(app, from, to)
            app.Params.(to) = app.Params.(from);
            app.setCtlValues(to);
            app.refresh(to,false);
        end

        function onMissionSelect(app, src)
            idx = find(strcmp(src.Items, src.Value),1);
            app.loadMission(idx);
        end

        function onTabChange(app, ctx)
            h = app.H.(ctx);
            if h.tg.SelectedTab == h.tabExplain
                h.tabExplain.Title = 'Summary of Changes';
            end
        end

        function refresh(app, ctx, fast)
            if nargin < 3, fast = false; end
            out = solveNozzleTurbine(app.Params.(ctx));
            app.Out.(ctx) = out;
            switch ctx
                case 'sim',     app.updateSim(out, fast);
                case 'mission', app.updateMission(out, fast);
                case {'cmpA','cmpB'}, app.updateCompare(ctx,fast);
            end
        end

        function setBase(app, ctx)
            app.Base.(ctx) = struct('p',app.Params.(ctx),'out',app.Out.(ctx));
        end

        function settle(app, ctx, key)
            % Called when the user finishes a change: explain it, log it, and remember it.
            if ~isfield(app.Base,ctx), app.setBase(ctx); return; end
            b = app.Base.(ctx);
            if isequal(b.p, app.Params.(ctx)), return; end
            if any(strcmp(ctx,{'sim','mission'}))
                h = app.H.(ctx);
                h.explain.HTMLSource = NozzleTurbineLab.explainHtml(key,b.p,b.out,app.Params.(ctx),app.Out.(ctx));
                if h.tg.SelectedTab ~= h.tabExplain
                    h.tabExplain.Title = 'Summary of Changes *';
                end
            end
            if strcmp(ctx,'sim'), app.recordHistory(); end
            app.setBase(ctx);
        end
    end

    %% EXPERIMENT HISTORY
    methods (Access = private)
        function recordHistory(app)
            p = app.Params.sim;  o = app.Out.sim;
            if ~o.valid, return; end
            if ~isempty(app.Hist) && isequal(app.Hist(end).p, p), return; end
            app.Hist(end+1) = struct('p',p,'out',o,'t',char(datetime('now','Format','HH:mm:ss')));
            if numel(app.Hist) > 200, app.Hist(1) = []; end
            app.updateHistTable();
        end

        function D = histCells(app)
            % numeric version for CSV export
            n = numel(app.Hist);  D = cell(n,22);
            for i = 1:n
                p = app.Hist(i).p;  o = app.Hist(i).out;
                if p.nozzleOn, ns = 'ON'; else, ns = 'OFF'; end
                if p.turbineOn, ts = 'ON'; else, ts = 'OFF'; end
                D(i,:) = {i, app.Hist(i).t, p.gas, ns, ts, p.P1, p.T1, p.V1, p.mdot, p.P2, p.etaN, p.P3, p.V3, p.etaT, ...
                    o.N.dKE, o.V(2), o.T(2), o.Tb.wa, o.T(3), o.sys.W, o.sys.Wideal, 100*o.sys.etaOv};
            end
        end

        function D = histDisplay(app)
            % formatted text version
            n = numel(app.Hist);  D = cell(n,22);
            for i = 1:n
                p = app.Hist(i).p;  o = app.Hist(i).out;
                if p.nozzleOn, ns = 'ON'; p2 = sprintf('%.1f',p.P2); en = sprintf('%.3f',p.etaN); else, ns = 'OFF'; p2 = '-'; en = '-'; end
                if p.turbineOn
                    ts = 'ON'; p3 = sprintf('%.1f',p.P3); v3 = sprintf('%.1f',p.V3); et = sprintf('%.3f',p.etaT);
                    wi = sprintf('%.1f',o.sys.Wideal); ef = sprintf('%.2f',100*o.sys.etaOv);
                else
                    ts = 'OFF'; p3 = '-'; v3 = '-'; et = '-'; wi = '-'; ef = '-';
                end
                D(i,:) = {sprintf('%d',i), app.Hist(i).t, p.gas, ns, ts, sprintf('%.1f',p.P1), sprintf('%.1f',p.T1), ...
                    sprintf('%.1f',p.V1), sprintf('%.3f',p.mdot), p2, en, p3, v3, et, sprintf('%.2f',o.N.dKE), ...
                    sprintf('%.1f',o.V(2)), sprintf('%.1f',o.T(2)), sprintf('%.2f',o.Tb.wa), sprintf('%.1f',o.T(3)), ...
                    sprintf('%.2f',o.sys.W), wi, ef};
            end
        end

        function updateHistTable(app)
            h = app.H.sim.hist;
            h.Data = app.histDisplay();
            try, scroll(h,'bottom'); catch, end
        end

        function onHistSelect(app, evt)
            if ~isempty(evt.Indices), app.SelHist = evt.Indices(1,1); end
        end

        function ok = histHasSel(app)
            ok = app.SelHist >= 1 && app.SelHist <= numel(app.Hist);
            if ~ok
                uialert(app.UIFigure,'Click a row in the history table first.','Experiment History');
            end
        end

        function histRestore(app)
            if ~app.histHasSel(), return; end
            app.Params.sim = app.Hist(app.SelHist).p;
            app.setCtlValues('sim');
            app.refresh('sim',false);
            app.setBase('sim');
            app.H.sim.explain.HTMLSource = NozzleTurbineLab.messageHtml(sprintf('Restored the settings from experiment #%d.',app.SelHist));
            app.H.sim.tg.SelectedTab = app.H.sim.tabExplain;
        end

        function histSend(app, target)
            if ~app.histHasSel(), return; end
            app.Params.(target) = app.Hist(app.SelHist).p;
            app.setCtlValues(target);
            app.refresh(target,false);
            if strcmp(target,'cmpA'), nm = 'Case A'; else, nm = 'Case B'; end
            uialert(app.UIFigure,sprintf('Experiment #%d was loaded into %s. Open Comparison Mode to see it.',app.SelHist,nm), ...
                'Experiment History','Icon','success');
        end

        function histExport(app)
            if isempty(app.Hist), return; end
            [f,pth] = uiputfile('experiment_history.csv','Export experiment history');
            if isequal(f,0), return; end
            names = {'Run','Time','Fluid','Nozzle','Turbine','P1_kPa','T1_K','V1_ms','mdot_kgs','P2_kPa','etaN','P3_kPa','V3_ms','etaT', ...
                     'KEgain_kJkg','V2_ms','T2_K','ActualWork_kJkg','T3_K','Power_kW','IdealPower_kW','OverallEff_pct'};
            writetable(cell2table(app.histCells(),'VariableNames',names),fullfile(pth,f));
        end

        function histClear(app)
            app.Hist = app.Hist([]);
            app.SelHist = 0;
            app.updateHistTable();
            app.recordHistory();
        end
    end

    %% SIM UPDATES
    methods (Access = private)
        function updateSim(app, out, fast)
            h = app.H.sim;
            nIss = numel(out.issues);
            if nIss > 0, h.tabWarn.Title = sprintf('Warnings & Advice (%d)',nIss); else, h.tabWarn.Title = 'Warnings & Advice'; end
            if ~out.valid
                h.lamp.Color = [0.85 0.1 0.1];
                h.status.Text = ['INVALID: ' out.issues(1).title '. See the "Warnings & Advice" tab.'];
                app.setInvalidOverlay('sim',out);
                if ~fast, h.warnHtml.HTMLSource = NozzleTurbineLab.issuesHtml(out); end
                return
            end
            if nIss == 0
                h.lamp.Color = [0.2 0.75 0.3];
                h.status.Text = 'Valid operating point. All limits satisfied.';
            else
                h.lamp.Color = [0.95 0.7 0.1];
                h.status.Text = sprintf('Valid, but %d limit(s) exceeded - see the "Warnings & Advice" tab',nIss);
            end

            names = {'1  Nozzle inlet','2  Nozzle exit / turbine in','3  Turbine exit'};
            data = cell(3,7);
            for i = 1:3
                data(i,:) = {names{i}, round(out.P(i),2), round(out.T(i),2), round(out.V(i),2), ...
                    round(out.rho(i),4), round(out.A(i)*1e4,2), round(out.D(i)*100,2)};
            end
            h.tbl.Data = data;

            app.drawSchematic('sim', out);
            app.Prof.sim.dirty = true;
            tc = zeros(3,3);
            for i = 1:3, tc(i,:) = NozzleTurbineLab.tempColor(out.T(i)); end
            NozzleTurbineLab.barStations(h.axP, out.P, 'Pressure [kPa]', repmat([0.25 0.45 0.80],3,1));
            NozzleTurbineLab.barStations(h.axT, out.T, 'Temperature [K]', tc);
            NozzleTurbineLab.barStations(h.axV, out.V, 'Velocity [m/s]', repmat([0.30 0.65 0.40],3,1));

            if ~fast
                h.report.HTMLSource   = NozzleTurbineLab.reportHtml(out);
                h.warnHtml.HTMLSource = NozzleTurbineLab.issuesHtml(out);
            end
        end
    end

    %% MISSION UPDATES
    methods (Access = private)
        function M = buildMissions(app)
            b = app.defaultParams();
            M = struct('name',{},'brief',{},'fixed',{},'adj',{},'obj',{});
            mk = @NozzleTurbineLab.mkObj;

            %M1
            f = b; f.P1=500; f.T1=500; f.V1=10; f.mdot=1; f.P2=450; f.etaN=0.95; f.turbineOn=false;
            M(1).name  = 'M1  Nozzle Speed-Up';
            M(1).brief = {'DIFFICULTY: Beginner','', ...
                'Air enters a nozzle at 500 kPa, 500 K and 10 m/s.', ...
                'The turbine is out of service (bypassed).','', ...
                'GOAL: set the nozzle exit pressure so the jet leaves at 300 +/- 5 m/s.','', ...
                'LIMIT: do not over-expand the nozzle - keep the exit pressure at or above 300 kPa.','', ...
                'Think: where does the kinetic energy come from? (h1 + V1^2/2 = h2 + V2^2/2)'};
            M(1).fixed = f;  M(1).adj = {'P2'};
            M(1).obj = {mk('Nozzle exit velocity V2','300 +/- 5 m/s',@(o)o.V(2),'m/s', ...
                            @(o) abs(o.V(2)-300) <= 5,'Lower P2 to raise V2; raise P2 to lower it.'), ...
                        mk('Nozzle exit pressure P2','>= 300 kPa',@(o)o.P(2),'kPa', ...
                            @(o) o.P(2) >= 300,'Take a smaller pressure drop across the nozzle.')};

            % M2
            f = b; f.P1=1000; f.T1=700; f.V1=20; f.mdot=0.4; f.P2=700; f.etaN=0.92; f.P3=400; f.V3=30; f.etaT=0.85;
            M(2).name  = 'M2  Turbine Power Target';
            M(2).brief = {'DIFFICULTY: Beginner','', ...
                'Air at 1000 kPa, 700 K drives the nozzle + turbine.','', ...
                'GOAL: deliver 150 +/- 5 kW of shaft power.','', ...
                ['LIMITS: jet velocity must stay at or below 450 m/s; the turbine exhausts to atmosphere ' ...
                '(P3 >= 101.3 kPa); the supply provides at most 1.0 kg/s.'],'', ...
                'You control mass flow, P2 and P3.'};
            M(2).fixed = f;  M(2).adj = {'mdot','P2','P3'};
            M(2).obj = {mk('Shaft power','150 +/- 5 kW',@(o)o.sys.W,'kW',@(o) abs(o.sys.W-150) <= 5, ...
                            'More mass flow or a lower P3 (bigger pressure ratio) raises power.'), ...
                        mk('Jet velocity V2','<= 450 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) <= 450,'Raise P2.'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3, ...
                            'Cannot exhaust below atmospheric pressure.'), ...
                        mk('Mass flow','<= 1.0 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 1.0,'Reduce mass flow.')};

            %M3
            f = b; f.P1=1000; f.T1=800; f.V1=20; f.mdot=0.5; f.P2=350; f.etaN=0.88; f.P3=150; f.V3=30; f.etaT=0.80;
            M(3).name  = 'M3  Impulse-Turbine Feed';
            M(3).brief = {'DIFFICULTY: Intermediate','', ...
                ['An impulse turbine needs a fast jet, but the nozzle is lossy (' char(951) '_N = 0.88) ' ...
                'while the turbine has ' char(951) '_T = 0.80.'],'', ...
                ['GOAL: jet velocity >= 300 m/s, shaft power >= 200 kW, mass flow <= 1.0 kg/s, ' ...
                'and overall efficiency >= 77.5 %.'],'', ...
                'Overall efficiency compares the actual power with a loss-free (ideal) expansion from P1 to P3.', ...
                'You control mass flow, P2 and V3. Find the best split of the pressure drop.'};
            M(3).fixed = f;  M(3).adj = {'mdot','P2','V3'};
            M(3).obj = {mk('Jet velocity V2','>= 300 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) >= 300,'Lower P2.'), ...
                        mk('Overall efficiency','>= 77.5 %',@(o)100*o.sys.etaOv,'%', ...
                            @(o) ~isnan(o.sys.etaOv) && o.sys.etaOv >= 0.775,'Raise P2 (less drop in the lossy nozzle) but keep V2 >= 300.'), ...
                        mk('Shaft power','>= 200 kW',@(o)o.sys.W,'kW',@(o) o.sys.W >= 200,'Increase mass flow.'), ...
                        mk('Mass flow','<= 1.0 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 1.0,'Reduce mass flow.')};

            %M4
            f = b; f.P1=1200; f.T1=800; f.V1=20; f.mdot=0.4; f.P2=800; f.etaN=0.92; f.P3=120; f.V3=100; f.etaT=0.85;
            M(4).name  = 'M4  Exhaust Temperature Control';
            M(4).brief = {'DIFFICULTY: Intermediate','', ...
                'Air at 1200 kPa and 800 K feeds the nozzle (P2 is fixed at 800 kPa) and then the turbine.', ...
                'A heat-recovery boiler downstream needs the exhaust gas at 540 +/- 20 K.','', ...
                'GOAL: exhaust temperature T3 = 540 +/- 20 K while delivering at least 180 kW.','', ...
                'LIMITS: exhaust pressure P3 >= 101.3 kPa, exhaust velocity V3 <= 50 m/s, mass flow <= 0.8 kg/s.','', ...
                'You control mass flow, P3 and V3.','', ...
                'Think: a bigger pressure drop across the turbine extracts more work, so the exhaust leaves cooler.'};
            M(4).fixed = f;  M(4).adj = {'mdot','P3','V3'};
            M(4).obj = {mk('Exhaust temperature T3','540 +/- 20 K',@(o)o.T(3),'K',@(o) abs(o.T(3)-540) <= 20, ...
                            'Raise P3 to make the exhaust warmer; lower P3 to make it cooler.'), ...
                        mk('Shaft power','>= 180 kW',@(o)o.sys.W,'kW',@(o) o.sys.W >= 180,'Increase mass flow or lower V3.'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3,'Raise P3.'), ...
                        mk('Exhaust velocity V3','<= 50 m/s',@(o)o.V(3),'m/s',@(o) o.V(3) <= 50,'Lower V3.'), ...
                        mk('Mass flow','<= 0.8 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 0.8,'Reduce mass flow.')};

            %M5
            f = b; f.gas='Steam'; f.P1=2000; f.T1=700; f.V1=20; f.mdot=0.3; f.P2=800; f.etaN=0.92; f.P3=60; f.V3=40; f.etaT=0.85;
            M(5).name  = 'M5  Steam Turbine Stage';
            M(5).brief = {'DIFFICULTY: Intermediate','', ...
                'Superheated steam at 2000 kPa and 700 K drives the nozzle + turbine.','', ...
                'GOAL: deliver 300 +/- 15 kW of shaft power without letting the steam condense.','', ...
                ['LIMITS: jet velocity <= 450 m/s, exhaust pressure P3 >= 101.3 kPa, mass flow <= 1.0 kg/s, ' ...
                 'and the steam must stay superheated (no condensation) at every station.'],'', ...
                'You control mass flow, P2 and P3.','', ...
                'Think: steam condenses if it cools below its saturation temperature. Read the Warnings & Advice tab.'};
            M(5).fixed = f;  M(5).adj = {'mdot','P2','P3'};
            M(5).obj = {mk('Shaft power','300 +/- 15 kW',@(o)o.sys.W,'kW',@(o) abs(o.sys.W-300) <= 15,'Adjust mass flow or the pressures.'), ...
                        mk('Steam stays superheated','no condensation',@(o) double(~any(strcmp({o.issues.code},'STEAM_CONDENSES'))),'yes/no', ...
                            @(o) ~any(strcmp({o.issues.code},'STEAM_CONDENSES')),'Raise P3 or P2 so the steam does not cool below saturation.'), ...
                        mk('Jet velocity V2','<= 450 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) <= 450,'Raise P2.'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3,'Raise P3.'), ...
                        mk('Mass flow','<= 1.0 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 1.0,'Reduce mass flow.')};

            %M6
            f = b; f.P1=1200; f.T1=900; f.V1=25; f.mdot=0.5; f.P2=600; f.etaN=0.93; f.P3=300; f.V3=40; f.etaT=0.88;
            M(6).name  = 'M6  Integrated Challenge';
            M(6).brief = {'DIFFICULTY: Challenging','', ...
                'Operate both devices together under every limit at once.','', ...
                ['GOAL: 250 +/- 10 kW, overall efficiency >= 87.5 %, jet velocity >= 200 m/s ' ...
                '(the impulse turbine needs it), exhaust at P3 >= 101.3 kPa, exhaust velocity <= 60 m/s, ' ...
                'jet velocity <= 400 m/s, mass flow <= 1.0 kg/s.'],'', ...
                'You may also switch the nozzle ON/OFF. Does bypassing it help? Can you still meet the jet requirement?'};
            M(6).fixed = f;  M(6).adj = {'mdot','P2','P3','V3','nozzleOn'};
            M(6).obj = {mk('Shaft power','250 +/- 10 kW',@(o)o.sys.W,'kW',@(o) abs(o.sys.W-250) <= 10,'Adjust mass flow / P3.'), ...
                        mk('Overall efficiency','>= 87.5 %',@(o)100*o.sys.etaOv,'%', ...
                            @(o) ~isnan(o.sys.etaOv) && o.sys.etaOv >= 0.875,'Take only a small pressure drop in the nozzle.'), ...
                        mk('Jet velocity V2','>= 200 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) >= 200,'Lower P2 (or switch the nozzle ON).'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3,'Raise P3.'), ...
                        mk('Exhaust velocity V3','<= 60 m/s',@(o)o.V(3),'m/s',@(o) o.V(3) <= 60,'Lower V3.'), ...
                        mk('Jet velocity V2 (upper limit)','<= 400 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) <= 400,'Raise P2.'), ...
                        mk('Mass flow','<= 1.0 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 1.0,'Reduce mass flow.')};

            %M7
            f = b; f.gas='Nitrogen'; f.P1=1500; f.T1=1150; f.V1=25; f.mdot=0.4; f.P2=600; f.etaN=0.93; f.P3=250; f.V3=80; f.etaT=0.88;
            f.nozzleOn = false;
            M(7).name  = 'M7  Turbine Inlet Temperature Limit';
            M(7).brief = {'DIFFICULTY: Challenging','', ...
                'Nitrogen leaves a furnace at 1500 kPa and 1150 K. The turbine blades can only survive 1100 K.','', ...
                ['GOAL: 300 +/- 15 kW, overall efficiency >= 87.5 %, turbine inlet temperature <= 1100 K, jet velocity >= 300 m/s, ' ...
                 'exhaust at P3 >= 101.3 kPa, exhaust velocity <= 60 m/s, mass flow <= 1.2 kg/s.'],'', ...
                'You control the nozzle ON/OFF switch, mass flow, P2, P3 and V3.','', ...
                'Think: the gas cools as it speeds up in the nozzle. How much nozzle expansion is just enough?'};
            M(7).fixed = f;  M(7).adj = {'mdot','P2','P3','V3','nozzleOn'};
            M(7).obj = {mk('Shaft power','300 +/- 15 kW',@(o)o.sys.W,'kW',@(o) abs(o.sys.W-300) <= 15,'Adjust mass flow or P3.'), ...
                        mk('Overall efficiency','>= 87.5 %',@(o)100*o.sys.etaOv,'%', ...
                            @(o) ~isnan(o.sys.etaOv) && o.sys.etaOv >= 0.875,'Use a smaller pressure drop in the nozzle (raise P2).'), ...
                        mk('Turbine inlet temperature','<= 1100 K',@(o)o.T(2),'K',@(o) o.T(2) <= 1100,'Turn the nozzle ON and lower P2 so the gas cools before the turbine.'), ...
                        mk('Jet velocity V2','>= 300 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) >= 300,'Lower P2.'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3,'Raise P3.'), ...
                        mk('Exhaust velocity V3','<= 60 m/s',@(o)o.V(3),'m/s',@(o) o.V(3) <= 60,'Lower V3.'), ...
                        mk('Mass flow','<= 1.2 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 1.2,'Reduce mass flow.')};

            %M8
            f = b; f.gas='Air'; f.P1=1000; f.T1=700; f.V1=25; f.mdot=0.5; f.P2=600; f.etaN=0.90; f.P3=400; f.V3=100; f.etaT=0.85;
            M(8).name  = 'M8  Fluid Selection Challenge';
            M(8).brief = {'DIFFICULTY: Expert','', ...
                'Design an operating point from scratch. You may change the working fluid, both ON/OFF switches and every pressure, temperature and flow.','', ...
                ['GOAL: 200 +/- 10 kW from no more than 0.5 kg/s, with overall efficiency >= 83 %, jet velocity between 250 and 450 m/s, ' ...
                 'exhaust temperature >= 400 K, exhaust at P3 >= 101.3 kPa with V3 <= 60 m/s.'],'', ...
                'LIMITS: inlet pressure <= 1500 kPa, inlet temperature <= 1000 K, and NO operating-limit warnings of any kind.','', ...
                'Nozzle efficiency is fixed at 0.90 and turbine efficiency at 0.85.','', ...
                'Think: power per kg depends on c_p. Which fluid gives the most work for the least mass flow? Watch the warnings for each fluid.'};
            M(8).fixed = f;  M(8).adj = {'gas','nozzleOn','turbineOn','P1','T1','mdot','P2','P3','V3'};
            M(8).obj = {mk('Shaft power','200 +/- 10 kW',@(o)o.sys.W,'kW',@(o) abs(o.sys.W-200) <= 10,'Change the fluid, mass flow or pressure ratio.'), ...
                        mk('Mass flow','<= 0.5 kg/s',@(o)o.mdot,'kg/s',@(o) o.mdot <= 0.5,'Use a fluid with a higher c_p or a bigger pressure ratio.'), ...
                        mk('Overall efficiency','>= 83 %',@(o)100*o.sys.etaOv,'%', ...
                            @(o) ~isnan(o.sys.etaOv) && o.sys.etaOv >= 0.83,'Keep the nozzle ON but take less of the pressure drop in it.'), ...
                        mk('Jet velocity V2 (lower limit)','>= 250 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) >= 250,'Turn the nozzle ON and lower P2.'), ...
                        mk('Jet velocity V2 (upper limit)','<= 450 m/s',@(o)o.V(2),'m/s',@(o) o.V(2) <= 450,'Raise P2.'), ...
                        mk('Exhaust temperature T3','>= 400 K',@(o)o.T(3),'K',@(o) o.T(3) >= 400,'Raise T1 or reduce the pressure ratio.'), ...
                        mk('Exhaust pressure P3','>= 101.3 kPa',@(o)o.P(3),'kPa',@(o) o.P(3) >= 101.3,'Raise P3.'), ...
                        mk('Exhaust velocity V3','<= 60 m/s',@(o)o.V(3),'m/s',@(o) o.V(3) <= 60,'Lower V3.'), ...
                        mk('Inlet pressure P1','<= 1500 kPa',@(o)o.P(1),'kPa',@(o) o.P(1) <= 1500,'Lower P1.'), ...
                        mk('Inlet temperature T1','<= 1000 K',@(o)o.T(1),'K',@(o) o.T(1) <= 1000,'Lower T1.'), ...
                        mk('Operating-limit warnings','none',@(o) numel(o.issues),'count',@(o) isempty(o.issues),'Read the Warnings & Advice tab and fix each item.')};
        end

        function loadMission(app, idx)
            m = app.Missions(idx);
            h = app.H.mission;
            app.Mission.idx = idx;  app.Mission.attempts = 0;
            h.list.Value = h.list.Items{idx};
            app.Params.mission = m.fixed;
            app.setCtlValues('mission');
            C = app.Ctl.mission;
            for i = 1:size(app.ParamSpecs,1)
                k = app.ParamSpecs{i,1};
                en = NozzleTurbineLab.onoff(any(strcmp(k,m.adj)));
                C.(k).slider.Enable = en;  C.(k).edit.Enable = en;
            end
            C.gas.Enable = NozzleTurbineLab.onoff(any(strcmp('gas',m.adj)));
            C.nozzleSwitch.Enable  = NozzleTurbineLab.onoff(any(strcmp('nozzleOn',m.adj)));
            C.turbineSwitch.Enable = NozzleTurbineLab.onoff(any(strcmp('turbineOn',m.adj)));
            app.setText(h.brief, m.brief);
            h.attempts.Text = 'Attempts: 0';
            app.setText(h.feedback,'Adjust the available controls, then press "Submit for Evaluation".');
            h.explain.HTMLSource = NozzleTurbineLab.placeholderHtml();
            h.tabExplain.Title = 'Summary of Changes';
            app.refresh('mission',false);
            app.setBase('mission');
        end

        function [rows, nPass, hints] = evalObjectives(app, out)
            m = app.Missions(app.Mission.idx);
            n = numel(m.obj);
            rows = cell(n,4);  nPass = 0;  hints = {};
            for i = 1:n
                o = m.obj{i};
                val = o.f(out);
                ok  = o.pass(out);
                if ok, st = 'PASS'; nPass = nPass + 1; else, st = 'FAIL'; hints{end+1} = [o.label ': ' o.hint]; end %#ok<AGROW>
                if strcmp(o.unit,'yes/no')
                    act = NozzleTurbineLab.sel(val > 0.5,'Yes','No');
                elseif strcmp(o.unit,'count')
                    act = sprintf('%d',round(val));
                else
                    act = sprintf('%.2f %s',val,o.unit);
                end
                rows(i,:) = {o.label, o.target, act, st};
            end
        end

        function updateMission(app, out, fast)
            h = app.H.mission;
            m = app.Missions(app.Mission.idx);
            nIss = numel(out.issues);
            if nIss > 0, h.tabWarn.Title = sprintf('Warnings & Advice (%d)',nIss); else, h.tabWarn.Title = 'Warnings & Advice'; end
            if ~out.valid
                h.lamp.Color = [0.85 0.1 0.1];
                h.status.Text = 'Invalid operating point';
                app.setInvalidOverlay('mission',out);
                if ~fast, h.warnHtml.HTMLSource = NozzleTurbineLab.issuesHtml(out); end
                return
            end
            [rows, nPass] = app.evalObjectives(out);
            h.tbl.Data = rows;
            try, removeStyle(h.tbl); catch, end
            for i = 1:size(rows,1)
                if strcmp(rows{i,4},'PASS'), c = [0.75 0.95 0.75]; else, c = [0.98 0.78 0.78]; end
                addStyle(h.tbl, uistyle('BackgroundColor',c),'cell',[i 4]);
            end
            if nPass == numel(m.obj)
                h.lamp.Color = [0.2 0.75 0.3];
            elseif nPass > 0
                h.lamp.Color = [0.95 0.7 0.1];
            else
                h.lamp.Color = [0.85 0.1 0.1];
            end
            h.status.Text = sprintf('Objectives met: %d / %d',nPass,numel(m.obj));
            app.drawSchematic('mission', out);
            if ~fast, h.warnHtml.HTMLSource = NozzleTurbineLab.issuesHtml(out); end
        end

        function submitMission(app)
            out = app.Out.mission;  h = app.H.mission;
            app.Mission.attempts = app.Mission.attempts + 1;
            h.attempts.Text = sprintf('Attempts: %d',app.Mission.attempts);
            m = app.Missions(app.Mission.idx);
            h.tg.SelectedTab = h.tg.Children(1);
            if ~out.valid
                app.setText(h.feedback,['Operating point is physically invalid:' newline strjoin(out.warnings,newline)]);
                return
            end
            [~, nPass, hints] = app.evalObjectives(out);
            n = numel(m.obj);
            eff = out.sys.perfEff;  if isnan(eff), eff = 0; end
            score = 100*eff*nPass/n;
            if nPass == n
                if score >= 85, rate = 'EXCELLENT'; elseif score >= 75, rate = 'GOOD'; else, rate = 'ACCEPTABLE (look for ways to cut irreversibility)'; end
                res = ['MISSION COMPLETE - ' rate];
            else
                res = 'MISSION NOT YET COMPLETE';
            end
            L = {res, '', sprintf('Objectives met           : %d / %d',nPass,n), ...
                sprintf('Efficiency indicator     : %.1f %%  (overall efficiency; nozzle efficiency if turbine off)',100*eff), ...
                sprintf('Shaft power               : %.2f kW',out.sys.W), ...
                sprintf('Operating warnings        : %d',numel(out.warnings)), ...
                sprintf('Engineering score         : %.1f  = 100 x efficiency x (objectives met / total)',score)};
            if ~isempty(out.warnings), L = [L, {''}, out.warnings]; end
            if ~isempty(hints), L = [L, {'','HINTS:'}, cellfun(@(x) ['  - ' x],hints,'UniformOutput',false)]; end
            app.setText(h.feedback, L);
        end
    end

    %% COMPARISON UPDATES
    methods (Access = private)
        function updateCompare(app, ctx, fast)
            if nargin < 2, ctx = 'cmpA'; end
            if nargin < 3, fast = false; end
            if ~isfield(app.Out,'cmpA') || ~isfield(app.Out,'cmpB'), return; end
            A = app.Out.cmpA;  B = app.Out.cmpB;  h = app.H.compare;
            h.statA.Text = NozzleTurbineLab.caseStatus(A);
            h.statB.Text = NozzleTurbineLab.caseStatus(B);
            if fast
                if app.Out.(ctx).valid, app.drawSchematic(ctx, app.Out.(ctx)); else, app.setInvalidOverlay(ctx,app.Out.(ctx)); end
                return
            end
            if A.valid, app.drawSchematic('cmpA',A); else, app.setInvalidOverlay('cmpA',A); end
            if B.valid, app.drawSchematic('cmpB',B); else, app.setInvalidOverlay('cmpB',B); end
            app.Prof.cmp.dirty = true;
            if ~(A.valid && B.valid)
                h.summary.HTMLSource = NozzleTurbineLab.wrapHtml({'<h2>Comparison Summary</h2>', ...
                    ['<div class="card error">One of the two cases is not a valid operating point, so they cannot be compared. ' ...
                    'Read the message under that case''s controls and correct the setting.</div>']});
                return
            end
            h.summary.HTMLSource = NozzleTurbineLab.compareSummaryHtml(A,B);
            lab = {'1 In','2 Noz','3 Exit'};
            NozzleTurbineLab.groupBars(h.ax1,[A.T(:) B.T(:)],lab,'Temperature [K]');
            NozzleTurbineLab.groupBars(h.ax2,[A.P(:) B.P(:)],lab,'Pressure [kPa]');
            NozzleTurbineLab.groupBars(h.ax3,[A.V(:) B.V(:)],lab,'Velocity [m/s]');
            app.fillCompareTable(A,B);
        end

        function fillCompareTable(app, A, B)
            h = app.H.compare;
            S = {'H','Configuration','',''; ...
                 'T','Operating mode',@(o) NozzleTurbineLab.configText(o),''; ...
                 'H','Inlet Conditions','',''; ...
                 'N','Mass flow rate [kg/s]',@(o) o.mdot,'%.3f'; ...
                 'N','Inlet pressure P1 [kPa]',@(o) o.P(1),'%.1f'; ...
                 'N','Inlet temperature T1 [K]',@(o) o.T(1),'%.1f'; ...
                 'N','Inlet velocity V1 [m/s]',@(o) o.V(1),'%.1f'; ...
                 'N','Inlet volume flow [m^3/s]',@(o) o.sys.Vdot1,'%.4f'; ...
                 'H','Nozzle','',''; ...
                 'N','Exit pressure P2 [kPa]',@(o) o.P(2),'%.1f'; ...
                 'N','Exit temperature T2 [K]',@(o) o.T(2),'%.1f'; ...
                 'N','Exit velocity V2 [m/s]',@(o) o.V(2),'%.1f'; ...
                 'N','Kinetic energy gain [kJ/kg]',@(o) o.N.dKE,'%.2f'; ...
                 'N','Kinetic energy gain [kW]',@(o) o.sys.KEgain,'%.1f'; ...
                 'H','Turbine','',''; ...
                 'N','Exit pressure P3 [kPa]',@(o) o.P(3),'%.1f'; ...
                 'N','Exit temperature T3 [K]',@(o) o.T(3),'%.1f'; ...
                 'N','Exit velocity V3 [m/s]',@(o) o.V(3),'%.1f'; ...
                 'N','Ideal work [kJ/kg]',@(o) o.Tb.wi,'%.2f'; ...
                 'N','Actual work [kJ/kg]',@(o) o.Tb.wa,'%.2f'; ...
                 'H','System Performance','',''; ...
                 'N','Shaft power [kW]',@(o) o.sys.W,'%.2f'; ...
                 'N','Ideal power [kW]',@(o) o.sys.Wideal,'%.2f'; ...
                 'N','Overall efficiency [%]',@(o) 100*o.sys.etaOv,'%.2f'; ...
                 'N','Exit volume flow [m^3/s]',@(o) o.sys.Vdot3,'%.4f'};
            up = char(9650);  dn = char(9660);
            D = cell(0,5);  hdr = [];  cUp = zeros(0,2);  cDn = zeros(0,2);
            for i = 1:size(S,1)
                switch S{i,1}
                    case 'H'
                        D(end+1,:) = {upper(S{i,2}),'','','',''};  hdr(end+1) = size(D,1); %#ok<AGROW>
                    case 'T'
                        D(end+1,:) = {S{i,2},S{i,3}(A),S{i,3}(B),'',''}; %#ok<AGROW>
                    otherwise
                        a = S{i,3}(A);  b = S{i,3}(B);  f = S{i,4};
                        if isnan(a) || isnan(b)
                            D(end+1,:) = {S{i,2},'-','-','-','-'}; %#ok<AGROW>
                        else
                            d = b - a;
                            if abs(d) < 0.5*10^(-str2double(f(3)))
                                ds = 'no change';  ps = '-';
                            else
                                if d > 0, ar = up; else, ar = dn; end
                                ds = [ar ' ' sprintf(['%+' f(2:end)],d)];
                                if a ~= 0, ps = sprintf('%+.1f%%',100*d/abs(a)); else, ps = '-'; end
                                r = size(D,1) + 1;
                                if d > 0, cUp(end+1,:) = [r 4]; cUp(end+1,:) = [r 5]; else, cDn(end+1,:) = [r 4]; cDn(end+1,:) = [r 5]; end %#ok<AGROW>
                            end
                            D(end+1,:) = {S{i,2},sprintf(f,a),sprintf(f,b),ds,ps}; %#ok<AGROW>
                        end
                end
            end
            h.tbl.Data = D;
            try, removeStyle(h.tbl); catch, end
            addStyle(h.tbl,uistyle('HorizontalAlignment','center'),'column',2:5);
            if ~isempty(hdr), addStyle(h.tbl,uistyle('FontWeight','bold','BackgroundColor',[0.86 0.91 0.98]),'row',hdr); end
            if ~isempty(cUp), addStyle(h.tbl,uistyle('FontColor',[0.05 0.45 0.20]),'cell',cUp); end
            if ~isempty(cDn), addStyle(h.tbl,uistyle('FontColor',[0.75 0.15 0.10]),'cell',cDn); end
        end
    end

    %% THEORY PAGE UPDATES
    methods (Access = private)
        function refreshTheory(app)
            h = app.H.theory;
            ctx = h.src.Value;
            p = app.Params.(ctx);
            out = solveNozzleTurbine(p);
            nm = h.src.Items{strcmp(h.src.ItemsData,ctx)};
            h.concept.HTMLSource = NozzleTurbineLab.conceptHtml(p,out,nm);
            h.calc.HTMLSource    = NozzleTurbineLab.liveCalcHtml(p,out,nm);
        end
    end

    %% SIMULATOR ANIMATION
    methods (Access = private)
        function drawSchematic(app, key, out)
            ax = app.Axes.(key);
            mini = any(strcmp(key,{'cmpA','cmpB'}));
            if mini, fsP = 8; fsL = 8; fsW = 8; mkS = 13; pS = 4; else, fsP = 10; fsL = 10; fsW = 11; mkS = 16; pS = 5; end %#ok<NASGU>
            cla(ax);  hold(ax,'on');
            ax.XLim = [0 100];  ax.YLim = [-7 58];
            ax.XTick = [];  ax.YTick = [];  ax.XColor = 'k';  ax.YColor = 'k';
            ax.Box = 'on';  ax.LineWidth = 0.75;  ax.Color = [0.97 0.98 1.0];
            asp = (ax.Position(4)/65)/(ax.Position(3)/100);
            yc = 26;
            A1 = out.A(1);
            hh = @(A) min(max(12*sqrt(A/A1),4),24);
            h1 = 12;  h2 = hh(out.A(2));  h3 = hh(out.A(3));
            Ht2 = max(h2,18);  Ht3 = max(h3,18);
            sm  = @(t) 0.5 - 0.5*cos(pi*min(max(t,0),1));
            hAt = @(x) (x<12).*(h1/2) + (x>=12 & x<48).*((h1+(h2-h1)*sm((x-12)/32))/2) + ...
                       (x>=48 & x<84).*((Ht2+(Ht3-Ht2)*sm((x-48)/36))/2) + (x>=84).*(Ht3/2);

            % The displayed flow state glides toward the new state (see animTick), so changes appear in motion.
            tgt = NozzleTurbineLab.stateFromOut(out);
            cur = tgt;
            if isfield(app.Flow,key) && isfield(app.Flow.(key),'cur')
                cur = app.Flow.(key).cur;
                cur.cp = tgt.cp;  cur.R = tgt.R;  cur.k = tgt.k;  cur.nOn = tgt.nOn;  cur.tOn = tgt.tOn;
            end
            app.Flow.(key) = struct('cur',cur,'tgt',tgt);

            % ---- pipe, smooth converging nozzle and turbine casing (metal wall + colored flow channel)
            xv = [0:1:48, 48, 49:1:96];
            hv = hAt(xv);  hv(49) = h2/2;
            top = yc + hv;  bot = yc - hv;  K = numel(xv);
            % skid, nozzle pedestals and the metal wall with light/shadow edges
            rectangle(ax,'Position',[8 -0.9 81 1.3],'FaceColor',[0.40 0.42 0.46],'EdgeColor','k');
            for xf = [15 41]
                yb = yc - hAt(xf) - 1.6;
                patch(ax,[xf-1.6 xf+1.6 xf+1.1 xf-1.1],[0.4 0.4 yb yb],[0.45 0.47 0.52],'EdgeColor','k','LineWidth',1);
            end
            patch(ax,[xv fliplr(xv)],[top+1.6 fliplr(bot-1.6)],[0.62 0.65 0.70],'EdgeColor',[0.2 0.2 0.25],'LineWidth',1.5);
            plot(ax,xv,top+1.0,'-','Color',[0.88 0.90 0.94],'LineWidth',1.2);
            plot(ax,xv,bot-1.0,'-','Color',[0.36 0.39 0.45],'LineWidth',1.2);
            [Pv,Tv,~,rv] = NozzleTurbineLab.pathProps(cur,xv);
            C = NozzleTurbineLab.propColor(app.FlowProp,Pv,Tv,rv);
            Fc = [1:K-1; 2:K; K+2:2*K; K+1:2*K-1]';
            chan = patch(ax,'Faces',Fc,'Vertices',[xv(:) top(:); xv(:) bot(:)],'FaceVertexCData',[C;C], ...
                'FaceColor','interp','EdgeColor','none');
            patch(ax,[xv fliplr(xv)],[top fliplr(yc + 0.30*hv)],[1 1 1],'FaceAlpha',0.20,'EdgeColor','none');      % highlight (cylindrical sheen)
            patch(ax,[xv fliplr(xv)],[yc - 0.35*hv fliplr(bot)],[0 0 0],'FaceAlpha',0.12,'EdgeColor','none');    % shadow
            plot(ax,xv,top,'-','Color',[0.1 0.1 0.15],'LineWidth',2);
            plot(ax,xv,bot,'-','Color',[0.1 0.1 0.15],'LineWidth',2);
            fl = [12 48 84 96];  fh = [h1/2, Ht2/2, Ht3/2, Ht3/2];
            for i = 1:4
                rectangle(ax,'Position',[fl(i)-0.8 yc-fh(i)-2.4 1.6 2*fh(i)+4.8],'FaceColor',[0.35 0.37 0.41],'EdgeColor','k');
                plot(ax,[fl(i) fl(i)],[yc+fh(i)+1.5 yc-fh(i)-1.5],'o','MarkerSize',3,'MarkerFaceColor',[0.85 0.85 0.88],'MarkerEdgeColor','k');
            end
            xbt = [54 60 72 78];                       % casing split-line bolts
            plot(ax,xbt,yc + hAt(xbt) + 0.8,'o','MarkerSize',3,'MarkerFaceColor',[0.25 0.27 0.30],'MarkerEdgeColor','k');
            plot(ax,xbt,yc - hAt(xbt) - 0.8,'o','MarkerSize',3,'MarkerFaceColor',[0.25 0.27 0.30],'MarkerEdgeColor','k');

            % ---- stator (guide) vanes, then the rotor disc with curved buckets
            if out.p.turbineOn, vc = [0.15 0.15 0.20]; else, vc = [0.5 0.5 0.55]; end
            for yv = yc + [-5 0 5]
                plot(ax,[52.5 57.5],[yv-1.8 yv+1.8],'-','Color',vc,'LineWidth',3);
            end
            cx = 66;  r = 7.6;
            th = linspace(0,2*pi,70);
            patch(ax,cx + 8.1*asp*cos(th), yc + 8.1*sin(th),[0.50 0.53 0.58],'EdgeColor',[0.1 0.1 0.15],'LineWidth',2);        % shroud ring
            patch(ax,cx + r*asp*cos(th), yc + r*sin(th),[0.94 0.94 0.96],'EdgeColor',[0.15 0.15 0.2],'LineWidth',1.5);
            rb = linspace(3.2,7.2,6)';  cvv = 0.5*(rb-3.2)/4;  hw = linspace(0.085,0.04,6)';  thj = (0:11)*2*pi/12;
            blades = gobjects(1,12);
            for j = 1:12
                [bxj,byj] = NozzleTurbineLab.bladeXY(cx,yc,asp,thj(j),rb,cvv,hw);
                blades(j) = patch(ax,bxj,byj,[0.40 0.46 0.58],'EdgeColor',[0.08 0.10 0.16],'LineWidth',0.9);
            end
            patch(ax,cx + 3.0*asp*cos(th), yc + 3.0*sin(th),[0.25 0.27 0.30],'EdgeColor','k','LineWidth',1.5);
            patch(ax,cx + 1.8*asp*cos(th), yc + 1.8*sin(th),[0.62 0.64 0.68],'EdgeColor','k','LineWidth',1);
            plot(ax,cx,yc,'o','MarkerSize',4,'MarkerFaceColor',[0.15 0.15 0.18],'MarkerEdgeColor','k');

            % ---- shaft, coupling and generator
            Wk   = out.sys.W;
            isOn = out.p.turbineOn && Wk > 0;
            glow = 0;  if isOn, glow = min(1, Wk/app.WRef); end
            if isOn, lw = 2 + 6*glow;  sc = [0.25 0.25 0.28]; else, lw = 2;  sc = [0.7 0.7 0.72]; end
            plot(ax,[cx cx 70],[yc-2.8 5 5],'-','Color',sc,'LineWidth',lw);
            rectangle(ax,'Position',[67.4 3.4 2.4 3.2],'FaceColor',[0.3 0.3 0.34],'EdgeColor','k');
            gc = (1-glow)*[0.85 0.90 0.85] + glow*[0.45 0.90 0.50];
            rectangle(ax,'Position',[70 1 16 8],'Curvature',[0.25 0.45],'FaceColor',gc,'EdgeColor','k','LineWidth',1.5);
            rectangle(ax,'Position',[69.4 2.2 0.7 4.6],'FaceColor',[0.45 0.47 0.52],'EdgeColor','k');
            rectangle(ax,'Position',[85.9 2.2 0.7 4.6],'FaceColor',[0.45 0.47 0.52],'EdgeColor','k');
            rectangle(ax,'Position',[71 0.3 3 0.8],'FaceColor',[0.45 0.47 0.52],'EdgeColor','k');
            rectangle(ax,'Position',[82 0.3 3 0.8],'FaceColor',[0.45 0.47 0.52],'EdgeColor','k');
            ga = (0:7)*pi/4;
            plot(ax,78 + 3.4*asp*cos(ga),5 + 3.4*sin(ga),'o','MarkerSize',4,'MarkerFaceColor',[0.80 0.50 0.20],'MarkerEdgeColor',[0.4 0.25 0.1]);
            patch(ax,78 + 2.3*asp*cos(th), 5 + 2.3*sin(th),[0.88 0.88 0.92],'EdgeColor','k');
            gbar = plot(ax,[78-2.3*asp 78+2.3*asp],[5 5],'-','Color',[0.1 0.1 0.1],'LineWidth',3);
            gN = plot(ax,78+2.3*asp,5,'o','MarkerSize',5,'MarkerFaceColor',[0.85 0.15 0.1],'MarkerEdgeColor','k');
            gS = plot(ax,78-2.3*asp,5,'o','MarkerSize',5,'MarkerFaceColor',[0.15 0.30 0.85],'MarkerEdgeColor','k');
            text(ax,71.7,5,'GEN','Rotation',90,'HorizontalAlignment','center','FontWeight','bold','FontSize',7);
            plot(ax,[86 90],[5 5],'-','Color',[0.2 0.2 0.2],'LineWidth',2);

            % ---- bolt outline that fills from the bottom up with power
            Hb = 12;  bx = 94;  by = 5;
            Px = [0.60 0.10 0.42 0.28 0.90 0.55 0.75];
            Py = [1.00 0.40 0.40 0.00 0.62 0.62 1.00];
            bxs = bx + (Px-0.5)*0.7*Hb*asp;
            bys = by + (Py-0.5)*Hb;
            if glow > 0.01
                [fx,fy] = NozzleTurbineLab.clipBelow(bxs,bys,by - Hb/2 + glow*Hb);
                if numel(fx) >= 3, patch(ax,fx,fy,[1 0.85 0.1],'EdgeColor','none'); end
            end
            patch(ax,bxs,bys,[1 1 1],'FaceColor','none','EdgeColor',[0.15 0.15 0.15],'LineWidth',1.8);
            if mini
                text(ax,78.5,9.6,sprintf('Power = %.1f kW',Wk),'HorizontalAlignment','center','VerticalAlignment','bottom', ...
                    'FontWeight','bold','FontSize',fsW,'Color',[0.1 0.4 0.1]);
            else
                text(ax,78.6,10.6,sprintf('Electrical power = %.1f kW',Wk),'HorizontalAlignment','center', ...
                    'FontWeight','bold','FontSize',fsW,'Color',[0.1 0.4 0.1]);
            end

            % ---- labels and station read-outs (numbers glide to their new values)
            if out.p.nozzleOn, nz = 'NOZZLE (ON)'; else, nz = 'NOZZLE (BYPASSED)'; end
            if out.p.turbineOn, tb = 'TURBINE (ON)'; else, tb = 'TURBINE (OFF)'; end
            text(ax,30,12,nz,'HorizontalAlignment','center','FontWeight','bold','FontSize',fsL);
            text(ax,56,12,tb,'HorizontalAlignment','center','FontWeight','bold','FontSize',fsL);
            xs = [12 48 84];
            tops = yc + [h1 Ht2 Ht3]/2;
            stTxt = gobjects(1,3);
            for i = 1:3
                plot(ax,[xs(i) xs(i)],[tops(i)+2.4 41.4],'-','Color',[0.35 0.37 0.41],'LineWidth',3);
                plot(ax,xs(i),43,'o','MarkerSize',mkS,'MarkerFaceColor','w','MarkerEdgeColor','k');
                text(ax,xs(i),43,num2str(i),'HorizontalAlignment','center','FontWeight','bold','FontSize',fsL);
                stTxt(i) = text(ax,xs(i),45.5,NozzleTurbineLab.stLabel(cur,i,mini),'HorizontalAlignment','center', ...
                    'VerticalAlignment','bottom','FontSize',fsP);
            end

            % ---- color legend (full-size drawings only)
            if ~mini
                lg = NozzleTurbineLab.legendInfo(app.FlowProp);
                nb = 30;  xb = linspace(26,50,nb);
                Cb = NozzleTurbineLab.propColor(app.FlowProp,lg.P,lg.T,lg.rho);
                Fb = [1:nb-1; 2:nb; nb+2:2*nb; nb+1:2*nb-1]';
                patch(ax,'Faces',Fb,'Vertices',[xb(:) -3.6*ones(nb,1); xb(:) -1.6*ones(nb,1)],'FaceVertexCData',[Cb;Cb], ...
                    'FaceColor','interp','EdgeColor','k');
                text(ax,25.5,-2.6,lg.lo,'HorizontalAlignment','right','FontSize',8);
                text(ax,50.6,-2.6,lg.hi,'HorizontalAlignment','left','FontSize',8);
                text(ax,1,-5.4,'Dot size = gas density.  Dot speed = local velocity.','FontSize',8,'Color',[0.15 0.15 0.2]);
            end

            % ---- flow particles: size follows density, speed follows velocity
            N = 45;
            x = linspace(0,95,N);
            off = mod((1:N)*0.618,1)*1.6 - 0.8;
            xg = 0:1:96;
            [~,~,Vg,rg] = NozzleTurbineLab.pathProps(cur,xg);
            rRef = max(rg);
            szs = max(6,min(70,6 + 40*interp1(xg,rg,x)/rRef));
            part = scatter(ax,x,yc + off.*hAt(x)*0.8,szs,'filled','MarkerFaceColor','w','MarkerEdgeColor','k');
            ang = 0;
            if isfield(app.Sch,key) && isfield(app.Sch.(key),'ang'), ang = app.Sch.(key).ang; end
            app.Sch.(key) = struct('out',out,'part',part,'blades',blades,'x',x,'off',off,'ang',ang, ...
                'asp',asp,'yc',yc,'cx',cx,'rb',rb,'cvv',cvv,'hw',hw,'thj',thj,'on',isOn,'glow',glow, ...
                'chan',chan,'stTxt',stTxt,'gbar',gbar,'gN',gN,'gS',gS,'xv',xv,'xg',xg,'vG',Vg,'rG',rg,'rRef',rRef, ...
                'hAt',hAt,'mini',mini,'ovl',[]);
        end

        function recolor(app, key)
            s = app.Sch.(key);  cur = app.Flow.(key).cur;
            [Pv,Tv,~,rv] = NozzleTurbineLab.pathProps(cur,s.xv);
            C = NozzleTurbineLab.propColor(app.FlowProp,Pv,Tv,rv);
            set(s.chan,'FaceVertexCData',[C;C]);
            for i = 1:3, set(s.stTxt(i),'String',NozzleTurbineLab.stLabel(cur,i,s.mini)); end
            [~,~,s.vG,s.rG] = NozzleTurbineLab.pathProps(cur,s.xg);
            s.rRef = max(s.rG);
            app.Sch.(key) = s;
        end

        function setInvalidOverlay(app, key, out)
            if ~isfield(app.Sch,key) || isempty(out.issues), return; end
            s = app.Sch.(key);
            if ~isempty(s.ovl) && isvalid(s.ovl), delete(s.ovl); end
            if any(strcmp(key,{'cmpA','cmpB'})), fs = 8; else, fs = 12; end
            s.ovl = text(app.Axes.(key),50,28,{'INVALID OPERATING POINT',out.issues(1).title,'See the Warnings & Advice tab for the explanation'}, ...
                'HorizontalAlignment','center','BackgroundColor',[1 0.92 0.92],'EdgeColor',[0.8 0.1 0.1],'LineWidth',2, ...
                'FontWeight','bold','Color',[0.7 0.05 0.05],'FontSize',fs,'Margin',6);
            app.Sch.(key) = s;
        end

        function onFlowProp(app, val)
            app.FlowProp = val;
            app.H.sim.flowDD.Value = val;
            app.H.compare.flowDD.Value = val;
            keys = {'menu','sim','mission','cmpA','cmpB'};
            for i = 1:numel(keys)
                if isfield(app.Out,keys{i}) && isfield(app.Axes,keys{i}) && app.Out.(keys{i}).valid
                    app.drawSchematic(keys{i},app.Out.(keys{i}));
                end
            end
        end

        %% Live Flow Profiles
        function S = makeProfileSet(app, parent, cols, names)
            nS = size(cols,1);
            pos = [5 205 225 185; 237 205 225 185; 469 205 222 185; 5 10 225 185; 237 10 225 185; 469 10 222 185];
            ttl = {'Pressure [kPa]','Temperature [K]','Density [kg/m^3]','Velocity [m/s]','P-v Diagram','P-T Diagram'};
            S.ax = gobjects(1,6);
            for i = 1:6
                ax = app.makeAxes(parent,pos(i,:));  hold(ax,'on');  grid(ax,'on');  title(ax,ttl{i},'FontSize',10);
                S.ax(i) = ax;
            end
            for i = 1:4
                S.ax(i).XLim = [0 1];  S.ax(i).XTick = [0 0.5 1];  S.ax(i).XTickLabel = {'1 In','2 Noz','3 Exit'};
            end
            S.ln = gobjects(nS,4);  S.dot = gobjects(nS,4);  S.pv = gobjects(1,nS);  S.pvDot = gobjects(1,nS);  S.pvSt = gobjects(1,nS);
            S.pt = gobjects(1,nS);  S.ptDot = gobjects(1,nS);  S.ptSt = gobjects(1,nS);
            for j = 1:nS
                for i = 1:4
                    S.ln(j,i)  = plot(S.ax(i),[0 1],[0 1],'-','LineWidth',2,'Color',cols(j,:));
                    S.dot(j,i) = plot(S.ax(i),0,0,'o','MarkerFaceColor',cols(j,:),'MarkerEdgeColor','k','MarkerSize',8);
                end
                S.pv(j)    = plot(S.ax(5),[1 2],[1 2],'-','LineWidth',2,'Color',cols(j,:));
                S.pvSt(j)  = plot(S.ax(5),[1 1 1],[1 1 1],'s','MarkerSize',6,'MarkerFaceColor','w','MarkerEdgeColor',cols(j,:));
                S.pvDot(j) = plot(S.ax(5),1,1,'o','MarkerFaceColor',cols(j,:),'MarkerEdgeColor','k','MarkerSize',8);
                S.pt(j)    = plot(S.ax(6),[1 2],[1 2],'-','LineWidth',2,'Color',cols(j,:));
                S.ptSt(j)  = plot(S.ax(6),[1 1 1],[1 1 1],'s','MarkerSize',6,'MarkerFaceColor','w','MarkerEdgeColor',cols(j,:));
                S.ptDot(j) = plot(S.ax(6),1,1,'o','MarkerFaceColor',cols(j,:),'MarkerEdgeColor','k','MarkerSize',8);
            end
            S.ideal = plot(S.ax(5),[1 2],[1 2],'--','Color',[0.5 0.5 0.5],'LineWidth',1.2);
            S.idealT = plot(S.ax(6),[1 2],[1 2],'--','Color',[0.5 0.5 0.5],'LineWidth',1.2);
            xlabel(S.ax(5),'v [m^3/kg]','FontSize',9);  ylabel(S.ax(5),'P [kPa]','FontSize',9);
            xlabel(S.ax(6),'T [K]','FontSize',9);  ylabel(S.ax(6),'P [kPa]','FontSize',9);
            if nS > 1
                for j = 1:nS
                    x0 = 348 - 70 + (j-1)*140;
                    uilabel(parent,'Text','','Position',[x0-45 466 30 4],'BackgroundColor',cols(j,:));
                    uilabel(parent,'Text',names{j},'Position',[x0-10 457 80 22],'FontWeight','bold','FontSize',13);
                end
                uilabel(parent,'Text','Dot = flow moving along the path.  Dashed gray = loss-free reference from state 1.', ...
                    'Position',[90 432 520 20],'FontSize',11,'HorizontalAlignment','center');
            end
            S.dirty = true;  S.phase = 0;  S.data = cell(1,nS);
        end

        function updateProfiles(app, name, sts, recompute)
            S = app.Prof.(name);  nS = numel(sts);
            fld = {'P','T','rho','V'};
            if recompute || isempty(S.data{1})
                allv = zeros(4,2);  allv(:,1) = Inf;  allv(:,2) = -Inf;  pvx = [Inf -Inf];  pvy = [Inf -Inf];  ptx = [Inf -Inf];
                for j = 1:nS
                    d = NozzleTurbineLab.profileData(sts{j});
                    S.data{j} = d;
                    for i = 1:4
                        set(S.ln(j,i),'XData',d.s,'YData',d.(fld{i}));
                        allv(i,1) = min(allv(i,1),min(d.(fld{i})));  allv(i,2) = max(allv(i,2),max(d.(fld{i})));
                    end
                    set(S.pv(j),'XData',d.v,'YData',d.P);
                    set(S.pvSt(j),'XData',d.vSt,'YData',d.PSt);
                    set(S.pt(j),'XData',d.T,'YData',d.P);
                    set(S.ptSt(j),'XData',d.TSt,'YData',d.PSt);
                    pvx = [min(pvx(1),min(d.v)) max(pvx(2),max(d.v))];  pvy = [min(pvy(1),min(d.P)) max(pvy(2),max(d.P))];
                    ptx = [min(ptx(1),min(d.T)) max(ptx(2),max(d.T))];
                end
                d1 = S.data{1};  set(S.ideal,'XData',d1.vi,'YData',d1.Pq);  set(S.idealT,'XData',d1.Ti,'YData',d1.Pq);
                for i = 1:4
                    lo = allv(i,1);  hi = allv(i,2);  pad = max(0.08*(hi-lo),1e-3*max(abs(hi),1));
                    ylim(S.ax(i),[lo-pad hi+pad]);
                end
                px = max(0.08*(pvx(2)-pvx(1)),1e-6);  py = max(0.08*(pvy(2)-pvy(1)),1e-3);  tx = max(0.08*(ptx(2)-ptx(1)),0.5);
                xlim(S.ax(5),[max(pvx(1)-px,0) pvx(2)+px]);  ylim(S.ax(5),[max(pvy(1)-py,0) pvy(2)+py]);
                xlim(S.ax(6),[max(ptx(1)-tx,0) ptx(2)+tx]);  ylim(S.ax(6),[max(pvy(1)-py,0) pvy(2)+py]);
            end
            S.phase = mod(S.phase + 0.012,1);
            for j = 1:nS
                d = S.data{j};  idx = max(1,min(numel(d.s),ceil(S.phase*numel(d.s))));
                for i = 1:4, set(S.dot(j,i),'XData',d.s(idx),'YData',d.(fld{i})(idx)); end
                set(S.pvDot(j),'XData',d.v(idx),'YData',d.P(idx));
                set(S.ptDot(j),'XData',d.T(idx),'YData',d.P(idx));
            end
            app.Prof.(name) = S;
        end

        function tickProfiles(app, chg)
            if strcmp(char(app.Panels.sim.Visible),'on') && isfield(app.Prof,'sim') && isfield(app.Flow,'sim')
                h = app.H.sim;
                if h.tg.SelectedTab == h.tabFlow
                    app.updateProfiles('sim',{app.Flow.sim.cur},chg.sim || app.Prof.sim.dirty);
                    app.Prof.sim.dirty = false;
                end
            end
            if strcmp(char(app.Panels.compare.Visible),'on') && isfield(app.Prof,'cmp') && isfield(app.Flow,'cmpA') && isfield(app.Flow,'cmpB')
                h = app.H.compare;
                if h.tgC.SelectedTab == h.tabFlowC
                    app.updateProfiles('cmp',{app.Flow.cmpA.cur,app.Flow.cmpB.cur},chg.cmpA || chg.cmpB || app.Prof.cmp.dirty);
                    app.Prof.cmp.dirty = false;
                end
            end
        end

        function animTick(app)
            try
                if ~isvalid(app) || isempty(app.UIFigure) || ~isvalid(app.UIFigure), return; end
                keys = {'menu','sim','mission','cmpA','cmpB'};
                chg = struct('sim',false,'cmpA',false,'cmpB',false);
                for i = 1:numel(keys)
                    key = keys{i};
                    if any(strcmp(key,{'cmpA','cmpB'})), pk = 'compare'; else, pk = key; end
                    if ~isfield(app.Sch,key) || ~strcmp(char(app.Panels.(pk).Visible),'on'), continue; end
                    fl = app.Flow.(key);
                    [cur,changed] = NozzleTurbineLab.tweenState(fl.cur,fl.tgt);
                    if changed
                        app.Flow.(key).cur = cur;
                        app.recolor(key);
                        if isfield(chg,key), chg.(key) = true; end
                    end
                    s = app.Sch.(key);
                    rloc = interp1(s.xg,s.rG,s.x,'linear','extrap');
                    vloc = interp1(s.xg,s.vG,s.x,'linear','extrap');
                    vref = max([s.vG 100]);
                    s.x  = mod(s.x + 0.25 + 2.2*vloc/vref, 96);
                    set(s.part,'XData',s.x,'YData',s.yc + s.off.*s.hAt(s.x)*0.8,'SizeData',max(6,min(70,6 + 40*rloc/s.rRef)));
                    if s.on
                        s.ang = s.ang + 0.20*s.glow;
                        for j = 1:12
                            [bxj,byj] = NozzleTurbineLab.bladeXY(s.cx,s.yc,s.asp,s.ang + s.thj(j),s.rb,s.cvv,s.hw);
                            set(s.blades(j),'XData',bxj,'YData',byj);
                        end
                        ca = cos(s.ang);  sa = sin(s.ang);
                        set(s.gbar,'XData',[78-2.3*s.asp*ca 78+2.3*s.asp*ca],'YData',[5-2.3*sa 5+2.3*sa]);
                        set(s.gN,'XData',78+2.3*s.asp*ca,'YData',5+2.3*sa);
                        set(s.gS,'XData',78-2.3*s.asp*ca,'YData',5-2.3*sa);
                    end
                    app.Sch.(key) = s;
                end
                app.tickProfiles(chg);
            catch
            end
        end

        function setText(~, h, s)
            if ischar(s) || isstring(s)
                s = cellstr(splitlines(string(s)));
            end
            h.Value = s;
        end
    end

    %% STATIC HELPERS
    methods (Static, Access = private)
        function o = mkObj(label,target,f,unit,pass,hint)
            o = struct('label',label,'target',target,'f',f,'unit',unit,'pass',pass,'hint',hint);
        end

        function s = onoff(tf)
            if tf, s = 'on'; else, s = 'off'; end
        end

        function r = sel(tf,a,b)
            if tf, r = a; else, r = b; end
        end

        function s = numStr(x)
            s = sprintf('%.4g',x);
        end

        function styleToggle(btn, lbl, tf)
            btn.Value = tf;
            if tf
                btn.Text = [lbl ': ON'];   btn.BackgroundColor = [0.20 0.62 0.32];
            else
                btn.Text = [lbl ': OFF'];  btn.BackgroundColor = [0.60 0.60 0.60];
            end
        end

        function x = sig(v)
            x = str2double(sprintf('%.4g',v));
        end

        function c = tempColor(T)
            f = min(max((T-250)/950,0),1);
            c = [f, 0.55*(1-abs(2*f-1))+0.15, 1-f];
        end

        function gradPatch(ax,x,y,cdata)
            patch(ax,'Faces',1:4,'Vertices',[x(:) y(:)],'FaceVertexCData',cdata, ...
                'FaceColor','interp','EdgeColor','k','LineWidth',1.2);
        end

        function barStations(ax, vals, ttl, cdata)
            cla(ax);
            b = bar(ax,1:3,vals,0.6,'FaceColor','flat');
            b.CData = cdata;
            ax.XTick = 1:3;  ax.XTickLabel = {'1 In','2 Noz','3 Exit'};
            text(ax,1:3,vals,cellstr(compose('%.4g',vals)),'HorizontalAlignment','center', ...
                'VerticalAlignment','bottom','FontSize',9);
            ylim(ax,[0 max(max(vals)*1.2,eps)]);
            title(ax,ttl,'FontSize',11);  grid(ax,'on');
        end

        function groupBars(ax, Y, labels, ttl)
            cla(ax);
            bar(ax,1:size(Y,1),Y,'grouped');
            ax.XTick = 1:size(Y,1);  ax.XTickLabel = labels;
            ylim(ax,[0 max(max(Y(:))*1.4,eps)]);          % head-room so the legend never covers the bars
            title(ax,ttl,'FontSize',11);  grid(ax,'on');
            legend(ax,{'Case A','Case B'},'Location','northeast','FontSize',8,'Box','on');
        end

        function s = configText(o)
            if o.p.nozzleOn, n = 'Nozzle ON'; else, n = 'Nozzle BYPASS'; end
            if o.p.turbineOn, t = 'Turbine ON'; else, t = 'Turbine OFF'; end
            s = [n ', ' t ', ' o.p.gas];
        end

        function s = caseStatus(o)
            if ~o.valid
                s = ['INVALID: ' strjoin(o.warnings,' ')];
            elseif isempty(o.warnings)
                s = 'Valid. No warnings.';
            else
                s = sprintf('Valid with %d warning(s): %s',numel(o.warnings),o.warnings{1});
            end
        end

        %% HTML
        function css = pageCss()
            css = ['<style>' ...
                'body{font-family:"Segoe UI",Arial,sans-serif;font-size:14px;line-height:1.5;color:#1f2937;margin:12px 16px;}' ...
                'h1{font-size:22px;color:#1a3a6e;margin:0 0 6px 0;}' ...
                'h2{font-size:17px;color:#1a3a6e;border-bottom:2px solid #c7d6ef;padding-bottom:3px;margin:16px 0 8px 0;}' ...
                'h3{font-size:15px;color:#244c8f;margin:12px 0 4px 0;}' ...
                '.eq{background:#f1f5fb;border-left:4px solid #3b82f6;padding:6px 12px;margin:6px 0;font-family:Consolas,"Courier New",monospace;font-size:14px;}' ...
                '.note{background:#fff7e0;border-left:4px solid #f59e0b;padding:8px 12px;margin:10px 0;}' ...
                '.key{background:#eaf7ee;border-left:4px solid #22a152;padding:8px 12px;margin:10px 0;}' ...
                '.card{border-left:5px solid #64748b;background:#f8fafc;padding:8px 12px;margin:10px 0;border-radius:0 6px 6px 0;}' ...
                '.card.error{border-color:#d93025;background:#fdecea;}' ...
                '.card.warning{border-color:#f59e0b;background:#fff7e0;}' ...
                '.card.ok{border-color:#22a152;background:#eaf7ee;}' ...
                '.card.info{border-color:#3b82f6;background:#eef4ff;}' ...
                'table{border-collapse:collapse;width:100%;margin:6px 0;}' ...
                'td,th{border:1px solid #d5dbe6;padding:5px 8px;text-align:left;vertical-align:top;}' ...
                'th{background:#e8eefa;color:#1a3a6e;}' ...
                'table.kv td:last-child{text-align:right;font-weight:600;white-space:nowrap;}' ...
                'ul,ol{margin:4px 0 4px 20px;padding:0;} li{margin:5px 0;}' ...
                '.mono{font-family:Consolas,"Courier New",monospace;font-size:13px;}' ...
                '.res{font-weight:bold;color:#0b6b2e;white-space:nowrap;}' ...
                'details{border:1px solid #d5dbe6;border-radius:6px;margin:8px 0;background:#fff;}' ...
                'summary{cursor:pointer;padding:7px 10px;font-weight:600;color:#1a3a6e;background:#f3f6fc;border-radius:6px;}' ...
                'details[open]>summary{border-bottom:1px solid #d5dbe6;border-radius:6px 6px 0 0;}' ...
                '.body{padding:6px 12px 10px 12px;}' ...
                'summary .v{float:right;color:#0b6b2e;font-weight:bold;}' ...
                '.hero{background:#eef4ff;border:1px solid #c7d6ef;border-radius:8px;padding:8px 12px;text-align:center;margin-bottom:8px;}' ...
                '.hero .big{font-size:30px;font-weight:bold;color:#0b6b2e;} .hero .lbl{color:#475569;font-size:13px;}' ...
                '.up{color:#0b6b2e;font-weight:bold;} .down{color:#b3261e;font-weight:bold;} .bad{color:#b3261e;font-weight:bold;} .good{color:#0b6b2e;font-weight:bold;}' ...
                '.lab{background:#f7f9fd;border:1px dashed #94a3b8;border-radius:6px;padding:8px 12px;margin:8px 0;}' ...
                '.lab .sl{margin:6px 0;} .lab input[type=range]{width:90%;}' ...
                '.bar{background:#e5e9f2;border-radius:4px;margin:3px 0 8px 0;height:22px;} .bar div{height:22px;border-radius:4px;color:#fff;font-size:12px;line-height:22px;padding-left:6px;white-space:nowrap;overflow:hidden;}' ...
                '.steps{margin-top:4px;} .step{border-left:4px solid #3b82f6;background:#f6f9ff;border-radius:0 6px 6px 0;padding:5px 9px;margin:7px 0;}' ...
                '.step .sl{font-weight:700;color:#1a3a6e;font-size:13px;} .lbl{color:#475569;font-size:12px;margin-bottom:2px;}' ...
                '.step .eqn{font-family:Consolas,"Courier New",monospace;font-size:12px;color:#334155;margin:2px 0;word-break:break-word;}' ...
                '.step .rs{font-weight:700;color:#0b6b2e;font-size:14px;}' ...
                '.mb{background:#e5e9f2;border-radius:3px;height:10px;margin:3px 0;} .mb div{height:10px;border-radius:3px;}' ...
                'button{margin:2px 4px 6px 0;padding:3px 10px;}' ...
                '</style>'];
        end

        function h = wrapHtml(parts, script)
            if nargin < 2, script = ''; end
            h = ['<html><head><meta charset="utf-8">' NozzleTurbineLab.pageCss() '</head><body>' ...
                strjoin(parts(:).',newline) script '</body></html>'];
        end

        function h = messageHtml(msg)
            h = NozzleTurbineLab.wrapHtml({'<h2>Summary of Changes</h2>', ['<div class="card info">' msg '</div>']});
        end

        function h = placeholderHtml()
            h = NozzleTurbineLab.wrapHtml({'<h2>Summary of Changes</h2>', ...
                ['<div class="card info">Change any control (a slider, the working fluid, or a Nozzle / Turbine ON-OFF button) ' ...
                 'and release it. This tab then explains, step by step, how that change affects the jet velocity, kinetic energy, ' ...
                 'turbine inlet conditions, exhaust temperature and the overall power output.</div>'], ...
                '<p>Tip: try lowering the <b>Nozzle efficiency</b> and see how the effect travels through the whole system.</p>'});
        end

        function t = kvTable(rows)
            t = '<table class="kv">';
            for i = 1:size(rows,1)
                t = [t '<tr><td>' rows{i,1} '</td><td>' rows{i,2} '</td></tr>']; %#ok<AGROW>
            end
            t = [t '</table>'];
        end

        function st = stateFromOut(o)
            st = struct('P',o.P,'T',o.T,'V',o.V,'cp',o.gas.cp,'R',o.gas.R,'k',o.gas.k, ...
                        'nOn',logical(o.p.nozzleOn),'tOn',logical(o.p.turbineOn));
        end

        function [P,T] = seg(Pa,Pb,Ta,Tb,f)
            if abs(Pb-Pa) < 1e-9*Pa || Ta <= 0 || Tb <= 0
                P = Pa + (Pb-Pa)*f;  T = Ta + (Tb-Ta)*f;
            else
                P = Pa*(Pb/Pa)^f;  m = log(Tb/Ta)/log(Pb/Pa);  T = Ta*(P/Pa)^m;
            end
        end

        function [P,T,V,rho] = pathProps(st, xq)
            n = numel(xq);  P = zeros(1,n);  T = P;  V = P;
            for i = 1:n
                x = xq(i);
                if x <= 12
                    P(i) = st.P(1);  T(i) = st.T(1);  V(i) = st.V(1);
                elseif x < 48
                    f = (x-12)/36;
                    [P(i),T(i)] = NozzleTurbineLab.seg(st.P(1),st.P(2),st.T(1),st.T(2),f);
                    V(i) = sqrt(max(st.V(1)^2 + 2000*st.cp*(st.T(1) - T(i)),0));   % nozzle energy balance
                elseif x < 84
                    f = (x-48)/36;
                    [P(i),T(i)] = NozzleTurbineLab.seg(st.P(2),st.P(3),st.T(2),st.T(3),f);
                    V(i) = st.V(2) + (st.V(3) - st.V(2))*f;
                else
                    P(i) = st.P(3);  T(i) = st.T(3);  V(i) = st.V(3);
                end
            end
            rho = P./(st.R*T);
        end

        function C = propColor(prop, P, T, rho)
            n = numel(P);  C = zeros(n,3);
            switch prop
                case 'Pressure'
                    f = (log(P) - log(20))/(log(3000) - log(20));
                    stops = [0.27 0.00 0.33; 0.13 0.57 0.55; 0.99 0.91 0.14];
                case 'Density'
                    f = (log(rho) - log(0.03))/(log(20) - log(0.03));
                    stops = [0.93 0.97 0.93; 0.30 0.70 0.55; 0.00 0.30 0.20];
                otherwise
                    for i = 1:n, C(i,:) = NozzleTurbineLab.tempColor(T(i)); end
                    return
            end
            f = min(max(f(:),0),1);
            for q = 1:3, C(:,q) = interp1([0 0.5 1],stops(:,q),f); end
        end

        function lg = legendInfo(prop)
            nb = 30;
            lg.P = 100*ones(1,nb);  lg.T = 500*ones(1,nb);  lg.rho = ones(1,nb);
            switch prop
                case 'Pressure'
                    lg.P = logspace(log10(20),log10(3000),nb);
                    lg.lo = 'Color = Pressure:  20 kPa';  lg.hi = '3000 kPa (log scale)';
                case 'Density'
                    lg.rho = logspace(log10(0.03),log10(20),nb);
                    lg.lo = 'Color = Density:  0.03 kg/m^3';  lg.hi = '20 kg/m^3 (log scale)';
                otherwise
                    lg.T = linspace(250,1200,nb);
                    lg.lo = 'Color = Temperature:  250 K';  lg.hi = '1200 K';
            end
        end

        function [cur,changed] = tweenState(cur, tgt)
            cur.cp = tgt.cp;  cur.R = tgt.R;  cur.k = tgt.k;  cur.nOn = tgt.nOn;  cur.tOn = tgt.tOn;
            changed = false;  fl = {'P','T','V'};
            for q = 1:3
                d = tgt.(fl{q}) - cur.(fl{q});
                if any(abs(d) > 2e-3*abs(tgt.(fl{q})) + 1e-9)
                    cur.(fl{q}) = cur.(fl{q}) + 0.3*d;  changed = true;
                else
                    cur.(fl{q}) = tgt.(fl{q});
                end
            end
        end

        function s = stLabel(st, i, mini)
            rho = st.P(i)/(st.R*st.T(i));
            if mini
                s = sprintf('P = %.0f kPa\nT = %.0f K\nV = %.0f m/s',st.P(i),st.T(i),st.V(i));
            else
                s = sprintf('P = %.0f kPa\nT = %.0f K\n%s = %.2f kg/m^3\nV = %.0f m/s',st.P(i),st.T(i),char(961),rho,st.V(i));
            end
        end

        function d = profileData(st)
            xs = 12:1:84;
            [P,T,V,rho] = NozzleTurbineLab.pathProps(st,xs);
            v = st.R*T./P;
            Pq = linspace(min(P),max(P),60);
            vi = (st.R*st.T(1)/st.P(1))*(st.P(1)./Pq).^(1/st.k);
            Ti = st.T(1)*(Pq/st.P(1)).^((st.k-1)/st.k);
            d = struct('s',(xs-12)/72,'P',P,'T',T,'V',V,'rho',rho,'v',v,'Pq',Pq,'vi',vi,'Ti',Ti, ...
                'vSt',st.R*st.T./st.P,'PSt',st.P,'TSt',st.T);
        end

        function [x,y] = bladeXY(cx,yc,asp,ang,rb,cvv,hw)
            a  = ang + cvv;
            xu = cx + asp*rb.*cos(a+hw);  yu = yc + rb.*sin(a+hw);
            xl = cx + asp*rb.*cos(a-hw);  yl = yc + rb.*sin(a-hw);
            x = [xu; flipud(xl)];  y = [yu; flipud(yl)];
        end

        function [xo,yo] = clipBelow(x,y,yc)
            n = numel(x);  xo = [];  yo = [];
            for i = 1:n
                j = mod(i,n) + 1;
                inI = y(i) <= yc;  inJ = y(j) <= yc;
                if inI, xo(end+1) = x(i); yo(end+1) = y(i); end %#ok<AGROW>
                if inI ~= inJ
                    t = (yc - y(i))/(y(j) - y(i));
                    xo(end+1) = x(i) + t*(x(j) - x(i));  yo(end+1) = yc; %#ok<AGROW>
                end
            end
        end

        function s = calcSteps(rows)
            s = '<div class="steps">';
            for i = 1:size(rows,1)
                s = [s '<div class="step"><div class="sl">' rows{i,1} '</div><div class="eqn">' rows{i,2} ...
                     '</div><div class="rs">' rows{i,3} '</div></div>']; %#ok<AGROW>
            end
            s = [s '</div>'];
        end

        function h = compareSummaryHtml(A,B)
            P = {'<h2>Comparison Summary</h2>'};
            P{end+1} = sprintf('<table><tr><th style="width:50%%">Case A</th><th>Case B</th></tr><tr><td>%s</td><td>%s</td></tr></table>', ...
                NozzleTurbineLab.configText(A),NozzleTurbineLab.configText(B));
            M = {'Shaft power','kW',@(o) o.sys.W,1; 'Overall efficiency','%',@(o) 100*o.sys.etaOv,1; ...
                 'Jet velocity V<sub>2</sub>','m/s',@(o) o.V(2),1; 'Nozzle KE gain','kJ/kg',@(o) o.N.dKE,2; ...
                 'Turbine actual work','kJ/kg',@(o) o.Tb.wa,2; 'Exhaust temperature T<sub>3</sub>','K',@(o) o.T(3),1};
            t = ['<table><tr><th>Metric</th><th>Case A</th><th>Case B</th><th>Difference (B - A)</th>' ...
                 '<th style="width:22%">A (blue) / B (orange)</th></tr>'];
            for i = 1:size(M,1)
                a = M{i,3}(A);  b = M{i,3}(B);  d = b - a;  f = ['%.' num2str(M{i,4}) 'f'];
                if isnan(a) || isnan(b)
                    t = [t '<tr><td>' M{i,1} '</td><td>-</td><td>-</td><td>-</td><td></td></tr>']; %#ok<AGROW>
                    continue
                end
                mx = max(abs(a),abs(b));  if mx == 0, mx = 1; end
                if abs(d) < 0.5*10^(-M{i,4})
                    ds = 'no change';
                else
                    if d > 0, ds = ['<span class="up">&#9650; ' sprintf(['%+' f(2:end)],d) '</span>'];
                    else, ds = ['<span class="down">&#9660; ' sprintf(['%+' f(2:end)],d) '</span>']; end
                end
                t = [t sprintf(['<tr><td>%s</td><td>' f ' %s</td><td><b>' f ' %s</b></td><td>%s</td>' ...
                    '<td><div class="mb"><div style="width:%.0f%%;background:#3b82f6"></div></div>' ...
                    '<div class="mb"><div style="width:%.0f%%;background:#f59e0b"></div></div></td></tr>'], ...
                    M{i,1},a,M{i,2},b,M{i,2},ds,100*abs(a)/mx,100*abs(b)/mx)]; %#ok<AGROW>
            end
            P{end+1} = [t '</table>'];

            L = {};
            Wa = A.sys.W;  Wb = B.sys.W;  dW = Wb - Wa;
            if abs(dW) < 0.05
                L{end+1} = sprintf('Both cases deliver the same shaft power (<b>%.1f kW</b>).',Wa);
            else
                if dW > 0, hi = 'B'; lo = 'A'; lw = Wa; else, hi = 'A'; lo = 'B'; lw = Wb; end
                L{end+1} = sprintf('Case %s delivers <b>%.1f kW more</b> shaft power than Case %s (%.1f%% higher).',hi,abs(dW),lo,100*abs(dW)/max(abs(lw),eps));
            end
            if ~isnan(A.sys.etaOv) && ~isnan(B.sys.etaOv)
                de = 100*(B.sys.etaOv - A.sys.etaOv);
                if abs(de) < 0.05
                    L{end+1} = 'The overall efficiency is essentially the same in both cases.';
                else
                    L{end+1} = sprintf('Overall efficiency is higher in Case %s by <b>%.1f percentage points</b>.',NozzleTurbineLab.sel(de>0,'B','A'),abs(de));
                end
            end
            dV = B.V(2) - A.V(2);
            if abs(dV) >= 0.05
                L{end+1} = sprintf('The jet leaving the nozzle is faster in Case %s by <b>%.1f m/s</b> (%.1f vs. %.1f m/s).',NozzleTurbineLab.sel(dV>0,'B','A'),abs(dV),A.V(2),B.V(2));
            end
            dT = B.T(3) - A.T(3);
            if abs(dT) >= 0.05
                L{end+1} = sprintf('The exhaust is hotter in Case %s by <b>%.1f K</b> (%.1f vs. %.1f K).',NozzleTurbineLab.sel(dT>0,'B','A'),abs(dT),A.T(3),B.T(3));
            end
            P{end+1} = '<h3>Key Takeaways</h3><ul>';
            for i = 1:numel(L), P{end+1} = ['<li>' L{i} '</li>']; end %#ok<AGROW>
            P{end+1} = '</ul>';

            keys = {'gas','nozzleOn','turbineOn','P1','T1','V1','mdot','P2','etaN','P3','V3','etaT'};
            lbl  = {'Working Fluid','Nozzle ON','Turbine ON','P1 [kPa]','T1 [K]','V1 [m/s]','Mass flow [kg/s]','P2 [kPa]', ...
                    'Nozzle efficiency','P3 [kPa]','V3 [m/s]','Turbine efficiency'};
            D = {};
            for i = 1:numel(keys)
                va = A.p.(keys{i});  vb = B.p.(keys{i});
                if isequal(va,vb), continue; end
                if ischar(va)
                    sa = va;  sb = vb;
                elseif islogical(va)
                    sa = NozzleTurbineLab.sel(va,'ON','OFF');  sb = NozzleTurbineLab.sel(vb,'ON','OFF');
                else
                    sa = sprintf('%.4g',va);  sb = sprintf('%.4g',vb);
                end
                D{end+1} = sprintf('<li>%s: <b>%s</b> &rarr; <b>%s</b></li>',lbl{i},sa,sb); %#ok<AGROW>
            end
            P{end+1} = '<h3>Settings That Differ (Case A to Case B)</h3>';
            if isempty(D), P{end+1} = '<p>The two cases use identical settings.</p>';
            else, P{end+1} = ['<ul>' strjoin(D,'') '</ul>']; end
            h = NozzleTurbineLab.wrapHtml(P);
        end

        %% Performance Report (on right-hand column of free play)
        function h = reportHtml(o)
            p = o.p;  g = o.gas;  n = (g.k-1)/g.k;
            if isnan(o.sys.etaOv), es = 'n/a'; else, es = sprintf('%.1f %%',100*o.sys.etaOv); end
            P = {sprintf(['<div class="hero"><div class="lbl">Net shaft power (ideal generator = electrical power)</div>' ...
                '<div class="big">%.1f kW</div><div class="lbl">Overall efficiency <b>%s</b> &nbsp;|&nbsp; Exhaust <b>%.0f K</b></div></div>'], ...
                o.sys.W, es, o.T(3))};
            sysRows = {'Net shaft power',sprintf('%.2f kW',o.sys.W); ...
                       'Ideal (loss-free) power',sprintf('%.2f kW',o.sys.Wideal); ...
                       'Overall efficiency',es; ...
                       'Mass flow',sprintf('%.3f kg/s',o.mdot); ...
                       'Inlet energy flow',sprintf('%.2f kW',o.sys.Ein); ...
                       'Exit energy flow',sprintf('%.2f kW',o.sys.Eout); ...
                       'Exhaust temperature',sprintf('%.1f K',o.T(3))};
            P{end+1} = ['<details open><summary>Overall System</summary><div class="body">' NozzleTurbineLab.kvTable(sysRows) '</div></details>'];

            if p.nozzleOn
                nr = {'Inlet P<sub>1</sub>',sprintf('%.1f kPa',o.P(1)); 'Inlet T<sub>1</sub>',sprintf('%.1f K',o.T(1)); ...
                      'Inlet V<sub>1</sub>',sprintf('%.1f m/s',o.V(1)); 'Exit P<sub>2</sub>',sprintf('%.1f kPa',o.P(2)); ...
                      'Exit T<sub>2</sub>',sprintf('%.1f K',o.T(2)); 'Exit V<sub>2</sub>',sprintf('%.1f m/s',o.V(2)); ...
                      'Ideal exit T<sub>2</sub>',sprintf('%.1f K',o.N.T2i); ...
                      'KE gain (actual)',sprintf('%.2f kJ/kg',o.N.dKE); 'KE gain (ideal)',sprintf('%.2f kJ/kg',o.N.dKEi); ...
                      'KE power',sprintf('%.1f kW',o.N.KEpower); 'Area ratio A<sub>2</sub>/A<sub>1</sub>',sprintf('%.3f',o.N.areaRatio); ...
                      'Nozzle efficiency',sprintf('%.3f',p.etaN)};
                steps = {'Ideal exit temperature T<sub>2,ideal</sub>', ...
                         sprintf('T<sub>1</sub> (P<sub>2</sub>/P<sub>1</sub>)<sup>n</sup> = %.1f &times; (%.1f / %.1f)<sup>%.4f</sup>',p.T1,p.P2,p.P1,n), ...
                         sprintf('= %.2f K',o.N.T2i); ...
                         'Kinetic energy gain', ...
                         sprintf('&eta;<sub>N</sub> &times; c<sub>p</sub> (T<sub>1</sub> - T<sub>2,ideal</sub>) = %.3f &times; %.4f &times; (%.1f - %.2f)',p.etaN,g.cp,p.T1,o.N.T2i), ...
                         sprintf('= %.2f kJ/kg',o.N.dKE); ...
                         'Exit velocity V<sub>2</sub>', ...
                         sprintf('&radic;(V<sub>1</sub><sup>2</sup> + 2000 &times; KE gain) = &radic;(%.1f<sup>2</sup> + 2000 &times; %.2f)',p.V1,o.N.dKE), ...
                         sprintf('= %.1f m/s',o.V(2)); ...
                         'Exit temperature T<sub>2</sub>', ...
                         sprintf('T<sub>1</sub> - KE gain / c<sub>p</sub> = %.1f - %.2f / %.4f',p.T1,o.N.dKE,g.cp), ...
                         sprintf('= %.2f K',o.T(2))};
                calc = ['<details><summary>Show Calculation</summary><div class="body">' ...
                    sprintf('<div class="lbl">n = (k - 1)/k = %.4f for %s</div>',n,g.name) NozzleTurbineLab.calcSteps(steps) '</div></details>'];
                P{end+1} = ['<details open><summary>Nozzle (ON)</summary><div class="body">' NozzleTurbineLab.kvTable(nr) calc '</div></details>'];
            else
                P{end+1} = ['<details open><summary>Nozzle (BYPASSED)</summary><div class="body">Straight duct: state 2 = state 1. ' ...
                    sprintf('V = %.1f m/s.',o.V(1)) '</div></details>'];
            end

            if p.turbineOn
                tr = {'Inlet P',sprintf('%.1f kPa',o.P(2)); 'Inlet T',sprintf('%.1f K',o.T(2)); 'Inlet V',sprintf('%.1f m/s',o.V(2)); ...
                      'Exit P<sub>3</sub>',sprintf('%.1f kPa',o.P(3)); 'Exit T<sub>3</sub>',sprintf('%.1f K',o.T(3)); ...
                      'Exit V<sub>3</sub>',sprintf('%.1f m/s',o.V(3)); 'Ideal exit T<sub>3</sub>',sprintf('%.1f K',o.Tb.T3i); ...
                      'Ideal work',sprintf('%.2f kJ/kg',o.Tb.wi); 'Actual work',sprintf('%.2f kJ/kg',o.Tb.wa); ...
                      'Power output',sprintf('%.2f kW',o.Tb.W); 'Turbine efficiency',sprintf('%.3f',p.etaT)};
                steps = {'Ideal exit temperature T<sub>3,ideal</sub>', ...
                         sprintf('T<sub>2</sub> (P<sub>3</sub>/P<sub>2</sub>)<sup>n</sup> = %.2f &times; (%.1f / %.1f)<sup>%.4f</sup>',o.T(2),p.P3,o.P(2),n), ...
                         sprintf('= %.2f K',o.Tb.T3i); ...
                         'Ideal work', ...
                         sprintf('c<sub>p</sub> (T<sub>2</sub> - T<sub>3,ideal</sub>) + (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000 = %.2f + %.2f',g.cp*(o.T(2)-o.Tb.T3i),o.Tb.dKEin), ...
                         sprintf('= %.2f kJ/kg',o.Tb.wi); ...
                         'Actual work', ...
                         sprintf('&eta;<sub>T</sub> &times; ideal work = %.3f &times; %.2f',p.etaT,o.Tb.wi), ...
                         sprintf('= %.2f kJ/kg',o.Tb.wa); ...
                         'Power output', ...
                         sprintf('mdot &times; w = %.3f &times; %.2f',p.mdot,o.Tb.wa), ...
                         sprintf('= %.2f kW',o.Tb.W)};
                calc = ['<details><summary>Show Calculation</summary><div class="body">' NozzleTurbineLab.calcSteps(steps) '</div></details>'];
                P{end+1} = ['<details open><summary>Turbine (ON)</summary><div class="body">' NozzleTurbineLab.kvTable(tr) calc '</div></details>'];
            else
                P{end+1} = '<details open><summary>Turbine (OFF)</summary><div class="body">No work is extracted: state 3 = state 2.</div></details>';
            end
            h = NozzleTurbineLab.wrapHtml(P);
        end

        %% Warnings & Advice
        function h = issuesHtml(o)
            P = {'<h2>Warnings &amp; Advice</h2>'};
            if isempty(o.issues)
                P{end+1} = ['<div class="card ok"><b>No limits exceeded.</b> This operating point is physically valid and inside every ' ...
                    'engineering limit the simulator checks.</div>'];
            else
                for i = 1:numel(o.issues)
                    s = o.issues(i);
                    if strcmp(s.sev,'error'), lab = 'INVALID OPERATING POINT'; else, lab = 'LIMIT EXCEEDED'; end
                    P{end+1} = sprintf(['<div class="card %s"><b>%s: %s</b>' ...
                        '<p><b>What is happening:</b> %s</p><p><b>Possible consequences:</b> %s</p>' ...
                        '<p><b>How to fix it:</b> %s</p></div>'],s.sev,lab,s.title,s.detail,s.consequence,s.fix); %#ok<AGROW>
                end
            end
            if ~isempty(o.limits)
                t = ['<h3>Operating-Limit Monitor</h3><p>A <b>hard limit</b> is a physical law: if it is violated the model cannot give an answer. ' ...
                     'A <b>design limit</b> is an engineering limit: the numbers are computed, but the machine would not be realistic or safe.</p>' ...
                     '<table><tr><th>Constraint</th><th>Type</th><th>Current Value</th><th>Limit</th><th>Status</th></tr>'];
                for i = 1:numel(o.limits)
                    L = o.limits(i);
                    if L.ok, st = '<span class="good">OK</span>';
                    elseif strcmp(L.kind,'Hard limit'), st = '<span class="bad">VIOLATED</span>';
                    else, st = '<span class="bad">EXCEEDED</span>'; end
                    t = [t '<tr><td>' L.name '</td><td>' L.kind '</td><td>' L.value '</td><td>' L.limit '</td><td>' st '</td></tr>']; %#ok<AGROW>
                end
                P{end+1} = [t '</table>'];
            end
            h = NozzleTurbineLab.wrapHtml(P);
        end

        %% "Summary of Changes" Tab
        function h = explainHtml(key,pO,oO,pN,oN)
            specs = NozzleTurbineLab.ParamSpecs;
            isNum = any(strcmp(specs(:,1),key));
            onw = @(tf) NozzleTurbineLab.sel(tf,'ON','OFF (bypassed)');
            if isNum
                sp = specs(strcmp(specs(:,1),key),:);
                ttl = sprintf('You changed <b>%s</b> from <b>%s</b> to <b>%s</b> %s.',sp{2}, ...
                    NozzleTurbineLab.numStr(pO.(key)),NozzleTurbineLab.numStr(pN.(key)),sp{3});
                up = pN.(key) > pO.(key);
            elseif strcmp(key,'gas')
                ttl = sprintf('You changed the working fluid from <b>%s</b> to <b>%s</b>.',pO.gas,pN.gas);  up = true;
            elseif strcmp(key,'nozzleOn')
                ttl = ['You switched the nozzle <b>' onw(pN.nozzleOn) '</b>.'];  up = pN.nozzleOn;
            else
                ttl = ['You switched the turbine <b>' NozzleTurbineLab.sel(pN.turbineOn,'ON','OFF') '</b>.'];  up = pN.turbineOn;
            end
            P = {'<h2>Summary of Changes</h2>', ['<div class="card info">' ttl '</div>']};
            if ~(oO.valid && oN.valid)
                P{end+1} = ['<div class="card error">One of the two operating points is physically invalid, so the two cases cannot be ' ...
                    'compared. Open the <b>Warnings &amp; Advice</b> tab to see what is wrong and how to fix it.</div>'];
                h = NozzleTurbineLab.wrapHtml(P);  return
            end
            irrelevant = (any(strcmp(key,{'P2','etaN'})) && ~pN.nozzleOn) || ...
                         (any(strcmp(key,{'P3','V3','etaT'})) && ~pN.turbineOn);
            if irrelevant
                if any(strcmp(key,{'P2','etaN'})), dev = 'nozzle is OFF (bypassed)'; else, dev = 'turbine is OFF'; end
                P{end+1} = ['<div class="card warning">This setting has <b>no effect</b> right now because the ' dev ...
                    '. Switch the device back ON to see its influence.</div>'];
                h = NozzleTurbineLab.wrapHtml(P);  return
            end
            items = NozzleTurbineLab.narrativeItems(key,up,pO,oO,pN,oN);
            P{end+1} = '<h3>How This Change Travels Through the System</h3><ol>';
            for i = 1:numel(items), P{end+1} = ['<li>' items{i} '</li>']; end %#ok<AGROW>
            P{end+1} = '</ol>';
            P{end+1} = NozzleTurbineLab.effectsTable(oO,oN);
            dW = oN.sys.W - oO.sys.W;
            if abs(dW) < 1e-9
                P{end+1} = '<div class="card info"><b>Bottom line:</b> the shaft power did not change.</div>';
            else
                P{end+1} = sprintf('<div class="card info"><b>Bottom line:</b> shaft power %s from <b>%.1f kW</b> to <b>%.1f kW</b> (%+.1f%%).</div>', ...
                    NozzleTurbineLab.sel(dW>0,'rose','fell'),oO.sys.W,oN.sys.W,100*dW/max(abs(oO.sys.W),eps));
            end
            h = NozzleTurbineLab.wrapHtml(P);
        end

        function t = effectsTable(oO,oN)
            rows = {'Nozzle KE gain [kJ/kg]',@(o) o.N.dKE,2; 'Jet velocity V<sub>2</sub> [m/s]',@(o) o.V(2),1; ...
                    'Nozzle exit = turbine inlet temperature [K]',@(o) o.T(2),1; 'KE entering the turbine [kJ/kg]',@(o) o.sys.KE2,2; ...
                    'Turbine ideal work [kJ/kg]',@(o) o.Tb.wi,2; 'Turbine actual work [kJ/kg]',@(o) o.Tb.wa,2; ...
                    'Exhaust temperature T<sub>3</sub> [K]',@(o) o.T(3),1; 'Shaft power [kW]',@(o) o.sys.W,2; ...
                    'Overall efficiency [%]',@(o) 100*o.sys.etaOv,2};
            t = '<h3>Before and After</h3><table><tr><th>Quantity</th><th>Before</th><th>After</th><th>Change</th></tr>';
            for i = 1:size(rows,1)
                a = rows{i,2}(oO);  b = rows{i,2}(oN);  d = b - a;  f = ['%.' num2str(rows{i,3}) 'f'];
                if isnan(d)
                    chg = '-';  cls = '';
                elseif abs(d) < 0.5*10^(-rows{i,3})
                    chg = 'no change';  cls = '';
                else
                    if d > 0, cls = 'up'; arrow = '&#9650;'; else, cls = 'down'; arrow = '&#9660;'; end
                    chg = sprintf(['<span class="' cls '">' arrow ' ' f ' (%+.1f%%)</span>'],d,100*d/max(abs(a),eps));
                end
                t = [t '<tr><td>' rows{i,1} '</td><td>' sprintf(f,a) '</td><td><b>' sprintf(f,b) '</b></td><td>' chg '</td></tr>']; %#ok<AGROW>
            end
            t = [t '</table>'];
        end

        function L = narrativeItems(key,up,pO,oO,pN,oN)
            sel = @NozzleTurbineLab.sel;
            ch  = @(a,b,f,u) sprintf(['<b>' f '</b> &rarr; <b>' f '</b> ' u],a,b);
            switch key
                case 'etaN'
                    L = {sprintf('Nozzle efficiency is the fraction of the <i>ideal</i> kinetic-energy gain that the real nozzle achieves. A %s value means %s of the pressure-drop energy is lost to friction.',sel(up,'higher','lower'),sel(up,'less','more'))
                        ['<b>Kinetic energy:</b> the ideal gain (fixed by P1, T1 and P2) stays at ' sprintf('%.1f kJ/kg',oN.N.dKEi) ', but the actual gain goes ' ch(oO.N.dKE,oN.N.dKE,'%.1f','kJ/kg') '.']
                        ['<b>Exit velocity:</b> since V2 = &radic;(V1<sup>2</sup> + 2000 &times; KE gain), the jet speed goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') '.']
                        ['<b>Exit temperature:</b> the nozzle is adiabatic, so enthalpy that is <i>not</i> turned into kinetic energy stays in the gas as heat. T<sub>2</sub> goes ' ch(oO.T(2),oN.T(2),'%.1f','K') ' (a ' sel(up,'cooler','warmer') ' gas leaves the nozzle).']
                        ['<b>Turbine inlet conditions:</b> the turbine now receives ' ch(oO.sys.KE2,oN.sys.KE2,'%.1f','kJ/kg') ' of kinetic energy at ' ch(oO.T(2),oN.T(2),'%.1f','K') ' (the pressure P<sub>2</sub> = ' sprintf('%.0f kPa',oN.P(2)) ' is unchanged).']
                        ['<b>Turbine work:</b> ideal work per kg goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') ', so actual work goes ' ch(oO.Tb.wa,oN.Tb.wa,'%.1f','kJ/kg') '.']};
                case 'P2'
                    L = {'P<sub>2</sub> splits the total pressure drop between the nozzle (P<sub>1</sub> to P<sub>2</sub>) and the turbine (P<sub>2</sub> to P<sub>3</sub>).'
                        ['<b>Nozzle pressure ratio</b> P2/P1 goes ' ch(pO.P2/pO.P1,pN.P2/pN.P1,'%.3f','') ', so the nozzle has a ' sel(up,'smaller','larger') ' pressure drop to work with. KE gain goes ' ch(oO.N.dKE,oN.N.dKE,'%.1f','kJ/kg') '.']
                        ['<b>Exit velocity</b> goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') ' and <b>exit temperature</b> goes ' ch(oO.T(2),oN.T(2),'%.1f','K') ' (' sel(up,'less enthalpy was converted to jet energy, so the gas stays warmer','more enthalpy was converted to jet energy, so the gas is cooler') ').']
                        ['<b>Turbine:</b> it now receives gas at ' ch(oO.P(2),oN.P(2),'%.0f','kPa') ', so its own pressure ratio P3/P2 goes ' ch(oO.P(3)/oO.P(2),oN.P(3)/oN.P(2),'%.3f','') '. Ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') '.']
                        'The total drop from P<sub>1</sub> to P<sub>3</sub> did not change, so the total energy available is almost the same. The small change in power comes from how the losses are shared between the two devices.'};
                case 'P1'
                    L = {sprintf('P<sub>1</sub> is the high-pressure side. With P<sub>2</sub> and P<sub>3</sub> fixed, a %s inlet pressure gives the system a %s overall pressure ratio.',sel(up,'higher','lower'),sel(up,'larger','smaller'))
                        ['<b>Overall pressure ratio</b> P1/P3 goes ' ch(oO.P(1)/oO.P(3),oN.P(1)/oN.P(3),'%.2f','') '.']
                        ['<b>Nozzle:</b> KE gain goes ' ch(oO.N.dKE,oN.N.dKE,'%.1f','kJ/kg') ' and jet velocity goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') '.']
                        ['<b>Turbine:</b> ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') ' and exhaust temperature goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']
                        ['<b>Density and size:</b> the inlet gas density P1/(R T1) goes ' ch(oO.rho(1),oN.rho(1),'%.2f','kg/m<sup>3</sup>') ', so for the same mass flow the inlet duct area goes ' ch(oO.A(1)*1e4,oN.A(1)*1e4,'%.1f','cm<sup>2</sup>') '.']};
                case 'T1'
                    L = {'Every kilogram of gas carries enthalpy h = c<sub>p</sub>T. The ideal energy drop across an expansion is proportional to the inlet temperature, so a hotter inlet gives more energy per kg.'
                        ['<b>Nozzle:</b> KE gain goes ' ch(oO.N.dKE,oN.N.dKE,'%.1f','kJ/kg') ' and jet velocity goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') '.']
                        ['<b>Turbine inlet temperature</b> goes ' ch(oO.T(2),oN.T(2),'%.1f','K') ' and ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') '.']
                        ['<b>Exhaust temperature</b> goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']};
                case 'V1'
                    L = {['The inlet gas already carries kinetic energy V<sub>1</sub><sup>2</sup>/2000, which goes ' ch(pO.V1^2/2000,pN.V1^2/2000,'%.2f','kJ/kg') '. This is energy the system does not have to create.']
                        ['<b>Jet velocity</b> goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') ' because the nozzle adds its kinetic-energy gain on top of what the gas already has.']
                        ['<b>Inlet duct area</b> for the same mass flow goes ' ch(oO.A(1)*1e4,oN.A(1)*1e4,'%.1f','cm<sup>2</sup>') ' (mass conservation: A = mdot/(&rho;V)).']
                        'The effect on power is small because inlet kinetic energy is tiny compared with the enthalpy of the gas.'};
                case 'mdot'
                    L = {sprintf('Mass flow only scales the <i>amount</i> of gas. Energy per kilogram does not change: V<sub>2</sub> stays %.1f m/s, T<sub>2</sub> stays %.1f K, T<sub>3</sub> stays %.1f K and the work stays %.1f kJ/kg.',oN.V(2),oN.T(2),oN.T(3),oN.Tb.wa)
                        ['<b>Power</b> = mdot &times; w, so it goes ' ch(oO.sys.W,oN.sys.W,'%.1f','kW') ' (directly proportional to the mass flow).']
                        ['<b>Flow areas</b> scale too: the nozzle exit area goes ' ch(oO.A(2)*1e4,oN.A(2)*1e4,'%.1f','cm<sup>2</sup>') '.']};
                case 'P3'
                    L = {sprintf('P<sub>3</sub> is the turbine back-pressure. A %s P<sub>3</sub> gives the turbine a %s pressure ratio to expand through.',sel(up,'higher','lower'),sel(up,'smaller','larger'))
                        sprintf('The nozzle is unaffected: jet velocity stays %.1f m/s and the turbine inlet temperature stays %.1f K.',oN.V(2),oN.T(2))
                        ['<b>Turbine pressure ratio</b> P3/P2 goes ' ch(oO.P(3)/oO.P(2),oN.P(3)/oN.P(2),'%.3f','') '; the ideal exit temperature goes ' ch(oO.Tb.T3i,oN.Tb.T3i,'%.1f','K') '.']
                        ['<b>Work:</b> ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') ' and the actual exhaust temperature goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']};
                case 'V3'
                    L = {'V<sub>3</sub> is how fast the gas leaves the turbine. The kinetic energy that leaves with the exhaust, V<sub>3</sub><sup>2</sup>/2000, is energy the turbine cannot use.'
                        ['<b>Exhaust kinetic energy</b> goes ' ch(oO.sys.KE3,oN.sys.KE3,'%.2f','kJ/kg') '.']
                        ['<b>Kinetic energy released inside the turbine</b> (V2<sup>2</sup> - V3<sup>2</sup>)/2000 goes ' ch(oO.Tb.dKEin,oN.Tb.dKEin,'%.1f','kJ/kg') '.']
                        ['<b>Work:</b> ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') ', actual work goes ' ch(oO.Tb.wa,oN.Tb.wa,'%.1f','kJ/kg') ' and exhaust temperature goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']};
                case 'etaT'
                    L = {sprintf('Turbine efficiency is the fraction of the <i>ideal</i> work that the real turbine delivers. A %s value means %s of the work is lost to friction and turbulence.',sel(up,'higher','lower'),sel(up,'less','more'))
                        sprintf('The nozzle and the turbine inlet conditions are unaffected (V<sub>2</sub> = %.1f m/s, T<sub>2</sub> = %.1f K).',oN.V(2),oN.T(2))
                        sprintf('The ideal work stays %.1f kJ/kg (it depends only on the inlet state, P<sub>3</sub> and V<sub>3</sub>), but the actual work goes %s.',oN.Tb.wi,ch(oO.Tb.wa,oN.Tb.wa,'%.1f','kJ/kg'))
                        ['<b>Exhaust temperature:</b> the undelivered work, (1 - &eta;<sub>T</sub>) &times; ideal work = ' sprintf('%.1f kJ/kg',(1-pN.etaT)*oN.Tb.wi) ', stays in the gas as heat, so T<sub>3</sub> goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']};
                case 'gas'
                    L = {['Each gas has its own c<sub>p</sub>, R and k: c<sub>p</sub> goes ' ch(oO.gas.cp,oN.gas.cp,'%.3f','kJ/kg&middot;K') ', R goes ' ch(oO.gas.R,oN.gas.R,'%.4f','kJ/kg&middot;K') ' and k goes ' ch(oO.gas.k,oN.gas.k,'%.3f','') '.']
                        ['The exponent (k-1)/k in the ideal-process relation goes ' ch((oO.gas.k-1)/oO.gas.k,(oN.gas.k-1)/oN.gas.k,'%.4f','') ', which changes how much the gas cools for the same pressure ratio.']
                        ['<b>Nozzle:</b> KE gain goes ' ch(oO.N.dKE,oN.N.dKE,'%.1f','kJ/kg') ' and jet velocity goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') '.']
                        ['<b>Turbine:</b> ideal work goes ' ch(oO.Tb.wi,oN.Tb.wi,'%.1f','kJ/kg') ' and exhaust temperature goes ' ch(oO.T(3),oN.T(3),'%.1f','K') '.']};
                case 'nozzleOn'
                    if pN.nozzleOn
                        L = {'The nozzle now takes the pressure drop from P<sub>1</sub> to P<sub>2</sub> and converts enthalpy into kinetic energy.'
                            ['<b>Jet velocity</b> goes ' ch(oO.V(2),oN.V(2),'%.1f','m/s') ' and <b>temperature</b> falls ' ch(oO.T(2),oN.T(2),'%.1f','K') '.']
                            ['<b>The turbine</b> now receives ' ch(oO.sys.KE2,oN.sys.KE2,'%.1f','kJ/kg') ' of kinetic energy at pressure P<sub>2</sub>.']
                            sprintf('The nozzle does not create energy and it is not perfect (&eta;<sub>N</sub> = %.2f), so total power changes only slightly. The nozzle matters because an impulse turbine needs a fast jet.',pN.etaN)};
                    else
                        L = {'The nozzle is now a straight duct: no expansion takes place before the turbine.'
                            ['<b>Velocity</b> returns to the inlet value ' ch(oO.V(2),oN.V(2),'%.1f','m/s') ' and the gas keeps its temperature ' ch(oO.T(2),oN.T(2),'%.1f','K') '.']
                            ['<b>The turbine</b> now sees the full inlet pressure ' sprintf('%.0f kPa',oN.P(2)) ' and must handle the entire pressure drop.']
                            'Because the nozzle losses disappear, power changes only slightly. The jet-velocity requirement of an impulse turbine would no longer be met.'};
                    end
                otherwise   % turbineOn
                    if pN.turbineOn
                        L = {'The turbine now extracts work from the gas.'
                            ['<b>Power</b> goes ' ch(oO.sys.W,oN.sys.W,'%.1f','kW') ' and the rotor and generator come to life.']
                            ['<b>Exhaust temperature</b> falls ' ch(oO.T(3),oN.T(3),'%.1f','K') ' because enthalpy leaves as shaft work.']};
                    else
                        L = {'With the turbine off no work is extracted, so the stream leaves at the nozzle exit state.'
                            ['<b>Power</b> goes ' ch(oO.sys.W,oN.sys.W,'%.1f','kW') ': the rotor stops and the generator produces nothing.']
                            ['<b>Exhaust temperature</b> rises ' ch(oO.T(3),oN.T(3),'%.1f','K') ' because all the energy stays in the gas.']};
                    end
            end
        end
    end

    %% THEORY PAGE HTML
    methods (Static, Access = private)
        function s = labHtml(id, defs, noteText)
            % defs: {key, label, min, max, step, current}
            s = ['<div class="lab"><b>Try it:</b> move the slider(s). The table compares the what-if case with your current setting.' noteText ...
                 '<div id="lab_' id '">'];
            for i = 1:size(defs,1)
                s = [s sprintf(['<div class="sl"><span>%s = <b id="v_%s_%s">%g</b></span><br>' ...
                    '<input type="range" data-key="%s" min="%g" max="%g" step="%g" value="%g" oninput="lab(''%s'')"></div>'], ...
                    defs{i,2},id,defs{i,1},defs{i,6},defs{i,1},defs{i,3},defs{i,4},defs{i,5},defs{i,6},id)]; %#ok<AGROW>
            end
            s = [s '<table id="tab_' id '"></table></div></div>'];
        end

        function s = jsBlock(p, g)
            tf = @(x) NozzleTurbineLab.sel(logical(x),'true','false');
            head = sprintf(['var P={cp:%.6g,R:%.6g,k:%.6g,P1:%.6g,T1:%.6g,V1:%.6g,mdot:%.6g,P2:%.6g,etaN:%.6g,' ...
                'P3:%.6g,V3:%.6g,etaT:%.6g,nOn:%s,tOn:%s};'], g.cp,g.R,g.k,p.P1,p.T1,p.V1,p.mdot,p.P2,p.etaN,p.P3,p.V3,p.etaT,tf(p.nozzleOn),tf(p.turbineOn));
            L = {
            'function ntSolve(p){'
            ' var n=(p.k-1)/p.k, cp=p.cp, P2,T2i,dKEi,dKE,V2,T2,P3,V3,T3i,dKEt,wi,wa,T3,W,Wid,ok=true;'
            ' if(p.nOn){P2=p.P2; if(P2>=p.P1){ok=false;} T2i=p.T1*Math.pow(P2/p.P1,n); dKEi=cp*(p.T1-T2i); dKE=p.etaN*dKEi;'
            '  V2=Math.sqrt(Math.max(p.V1*p.V1+2000*dKE,1)); T2=Math.max(p.T1-dKE/cp,1);}'
            ' else {P2=p.P1; T2i=p.T1; dKEi=0; dKE=0; V2=p.V1; T2=p.T1;}'
            ' if(p.tOn){P3=p.P3; V3=p.V3; if(P3>=P2){ok=false;} T3i=T2*Math.pow(P3/P2,n); dKEt=(V2*V2-V3*V3)/2000;'
            '  wi=cp*(T2-T3i)+dKEt; wa=p.etaT*wi; T3=Math.max(T2+(dKEt-wa)/cp,1);}'
            ' else {P3=P2; V3=V2; T3i=T2; dKEt=0; wi=0; wa=0; T3=T2;}'
            ' W=p.mdot*wa;'
            ' Wid=p.tOn ? p.mdot*(cp*(p.T1-p.T1*Math.pow(P3/p.P1,n))+(p.V1*p.V1-V3*V3)/2000) : 0;'
            ' return {ok:ok,dKE:dKE,V2:V2,T2:T2,wi:wi,wa:wa,T3:T3,W:W,eff:(Wid>0 ? 100*W/Wid : NaN)};'
            '}'
            'function f(x,d){ if(!isFinite(x)){return "-";} return x.toFixed(d); }'
            'function lab(id){'
            ' var q={}; for(var k in P){q[k]=P[k];}'
            ' var sl=document.querySelectorAll("#lab_"+id+" input");'
            ' for(var i=0;i<sl.length;i++){ var key=sl[i].getAttribute("data-key"); q[key]=parseFloat(sl[i].value);'
            '  document.getElementById("v_"+id+"_"+key).innerHTML=q[key]; }'
            ' var a=ntSolve(P), b=ntSolve(q);'
            ' var rows=[["Nozzle KE gain [kJ/kg]","dKE",2],["Jet velocity V2 [m/s]","V2",1],["Nozzle exit temperature T2 [K]","T2",1],'
            '  ["Turbine ideal work [kJ/kg]","wi",2],["Turbine actual work [kJ/kg]","wa",2],["Exhaust temperature T3 [K]","T3",1],'
            '  ["Shaft power [kW]","W",1],["Overall efficiency [%]","eff",1]];'
            ' var h="<tr><th>Quantity</th><th>Your setting</th><th>What-if</th><th>Change</th></tr>";'
            ' if(!b.ok){ h+="<tr><td colspan=4><b>Invalid combination.</b> Pressures must decrease: P1 &gt; P2 &gt; P3.</td></tr>"; }'
            ' else { for(var j=0;j<rows.length;j++){ var r=rows[j], x=a[r[1]], y=b[r[1]], d=y-x;'
            '  var cls=(isFinite(d)&&Math.abs(d)>1e-9)?(d>0?"up":"down"):"";'
            '  h+="<tr><td>"+r[0]+"</td><td>"+f(x,r[2])+"</td><td><b>"+f(y,r[2])+"</b></td><td class=\"" +cls+ "\">"+(isFinite(d)?(d>0?"+":"")+d.toFixed(r[2]):"-")+"</td></tr>"; } }'
            ' document.getElementById("tab_"+id).innerHTML=h;'
            '}'
            'function tog(o){ var d=document.querySelectorAll("details"); for(var i=0;i<d.length;i++){d[i].open=o;} }'
            'lab("noz"); lab("tur");'};
            s = ['<script>' head newline strjoin(L',newline) '</script>'];
        end

        function h = conceptHtml(p, o, nm)
            g = o.gas;  n = (g.k-1)/g.k;
            specs = NozzleTurbineLab.ParamSpecs;
            iP2 = find(strcmp(specs(:,1),'P2'));  iP3 = find(strcmp(specs(:,1),'P3'));
            sec = @(t,b) ['<h2>' t '</h2>' b];
            dd  = @(t,b) ['<details><summary>' t '</summary><div class="body">' b '</div></details>'];
            P = {};
            P{end+1} = sprintf('<h1>Concept Explorer</h1><p>Numbers shown come from: <b>%s</b>.</p>',nm);

            % 1 system and stations
            P{end+1} = sec('1. The System and Its Three Stations', ...
                ['<p>Gas flows through two steady-flow devices in series. The <b>nozzle</b> converts part of the gas enthalpy into kinetic energy ' ...
                 '(a fast jet). The <b>turbine</b> then extracts shaft work from the stream.</p>' ...
                 '<table><tr><th>Station</th><th>Location</th></tr><tr><td>1</td><td>Nozzle inlet</td></tr>' ...
                 '<tr><td>2</td><td>Nozzle exit = turbine inlet</td></tr><tr><td>3</td><td>Turbine exit</td></tr></table>']);

            % 2 modeling assumptions
            P{end+1} = sec('2. Modeling Assumptions', ...
                ['<ul><li>Steady state, steady flow; one inlet and one exit per device.</li><li>Ideal gas with constant specific heats.</li>' ...
                 '<li>Adiabatic devices; negligible potential-energy change; no leakage.</li><li>Uniform properties at each station.</li>' ...
                 '<li>The turbine inlet kinetic energy equals the nozzle exit kinetic energy.</li>' ...
                 '<li>The generator is ideal, so electrical power equals shaft power.</li>' ...
                 '<li>Warnings appear for jet velocity above 600 m/s, turbine inlet temperature above 1100 K, temperatures below 200 K, negative turbine work, and (for steam) condensation.</li></ul>']);

            % 3 working fluid
            P{end+1} = sec('3. Working Fluid (Ideal Gas)', ...
                [sprintf(['<div class="eq">P = &rho; R T &nbsp;&nbsp;&nbsp; h = c<sub>p</sub> T &nbsp;&nbsp;&nbsp; k = c<sub>p</sub>/c<sub>v</sub></div>' ...
                 '<table class="kv"><tr><td>Fluid</td><td>%s</td></tr><tr><td>c<sub>p</sub></td><td>%.4f kJ/kg&middot;K</td></tr>' ...
                 '<tr><td>R</td><td>%.4f kJ/kg&middot;K</td></tr><tr><td>c<sub>v</sub> = c<sub>p</sub> - R</td><td>%.4f kJ/kg&middot;K</td></tr>' ...
                 '<tr><td>k</td><td>%.4f</td></tr><tr><td>(k-1)/k</td><td>%.4f</td></tr></table>'],g.name,g.cp,g.R,g.cv,g.k,n) ...
                 ['<p>Enthalpy h = c<sub>p</sub>T is the energy each kilogram of gas carries (relative to 0 K). The specific-heat ratio k only appears ' ...
                  'in the exponent (k-1)/k used to find the ideal exit temperatures in Sections 5 and 6.</p>']]);

            % 4 steady-flow energy equation
            if o.valid
                nzNum = sprintf(['<p><b>With your numbers:</b></p><div class="mono">c<sub>p</sub>(T<sub>1</sub> - T<sub>2</sub>) = %.4f &times; (%.1f - %.2f) = <b>%.3f kJ/kg</b><br>' ...
                    '(V<sub>2</sub><sup>2</sup> - V<sub>1</sub><sup>2</sup>)/2000 = (%.1f<sup>2</sup> - %.1f<sup>2</sup>)/2000 = <b>%.3f kJ/kg</b></div>' ...
                    '<p>They are equal: the enthalpy the gas loses is exactly the kinetic energy it gains.</p>'], ...
                    g.cp,o.T(1),o.T(2),g.cp*(o.T(1)-o.T(2)),o.V(2),o.V(1),(o.V(2)^2-o.V(1)^2)/2000);
                tbNum = sprintf(['<p><b>With your numbers:</b></p><div class="mono">c<sub>p</sub>(T<sub>2</sub> - T<sub>3</sub>) = %.4f &times; (%.2f - %.2f) = %.3f kJ/kg<br>' ...
                    '(V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000 = %.3f kJ/kg<br>w = %.3f + %.3f = <b>%.3f kJ/kg</b> (matches the actual work from the turbine calculation)</div>'], ...
                    g.cp,o.T(2),o.T(3),g.cp*(o.T(2)-o.T(3)),(o.V(2)^2-o.V(3)^2)/2000,g.cp*(o.T(2)-o.T(3)),(o.V(2)^2-o.V(3)^2)/2000,o.Tb.wa);
            else
                nzNum = '<p>Set a valid operating point to see live numbers here.</p>';  tbNum = nzNum;
            end
            P{end+1} = sec('4. Steady-Flow Energy Equation', ...
                ['<div class="eq">Q - W = mdot [ (h<sub>out</sub> - h<sub>in</sub>) + (V<sub>out</sub><sup>2</sup> - V<sub>in</sub><sup>2</sup>)/2 ]</div>' ...
                 '<table><tr><th>Term</th><th>Meaning</th><th>In this system</th></tr>' ...
                 '<tr><td>Q</td><td>heat transfer</td><td>0 (both devices are adiabatic)</td></tr>' ...
                 '<tr><td>W</td><td>shaft power</td><td>0 in the nozzle; produced by the turbine</td></tr>' ...
                 '<tr><td>&Delta;h = c<sub>p</sub>&Delta;T</td><td>change in enthalpy</td><td>gas cools as it expands</td></tr>' ...
                 '<tr><td>&Delta;KE = &Delta;(V<sup>2</sup>)/2000</td><td>change in kinetic energy [kJ/kg]</td><td>jet speeds up in the nozzle, slows in the turbine</td></tr></table>' ...
                 '<p>With V in m/s, divide V<sup>2</sup>/2 by 1000 to get kJ/kg.</p>' ...
                 dd('Nozzle: Enthalpy Becomes Kinetic Energy', ['<div class="eq">h<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2 = h<sub>2</sub> + V<sub>2</sub><sup>2</sup>/2</div>' nzNum]) ...
                 dd('Turbine: Enthalpy and Kinetic Energy Become Shaft Work', ['<div class="eq">w = (h<sub>2</sub> - h<sub>3</sub>) + (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2</div>' tbNum])]);

            % 5 nozzle efficiency
            note = '';  if ~p.nozzleOn, note = ' <i>(The nozzle is OFF in these settings, so these sliders have no effect.)</i>'; end
            defsN = {'etaN',[char(951) 'N (nozzle efficiency)'],0.5,1,0.01,p.etaN; ...
                     'P2','P2 [kPa]',specs{iP2,4},min(specs{iP2,5},p.P1-1),1,p.P2};
            P{end+1} = sec('5. Nozzle Efficiency', ...
                ['<p>To judge how good a real device is, we compare it with an <b>ideal</b> version: the same inlet state and the same exit pressure, ' ...
                 'but no friction and no heat transfer. For an ideal gas the ideal exit temperature is:</p>' ...
                 '<div class="eq">T<sub>2,ideal</sub> = T<sub>1</sub> (P<sub>2</sub>/P<sub>1</sub>)<sup>(k-1)/k</sup> &nbsp;&nbsp; ideal KE gain = c<sub>p</sub> (T<sub>1</sub> - T<sub>2,ideal</sub>)</div>' ...
                 '<div class="eq">&eta;<sub>N</sub> = actual KE gain / ideal KE gain</div>' ...
                 '<p>Friction in the nozzle means the jet gains less kinetic energy than the ideal case. The enthalpy that is <i>not</i> converted stays in the gas as heat, so the exit is slower <b>and</b> warmer. ' ...
                 'The turbine then receives less jet energy and warmer gas, and the final power changes.</p>' ...
                 NozzleTurbineLab.labHtml('noz',defsN,note)]);

            % 6 turbine efficiency
            note = '';  if ~p.turbineOn, note = ' <i>(The turbine is OFF in these settings, so these sliders have no effect.)</i>'; end
            defsT = {'etaT',[char(951) 'T (turbine efficiency)'],0.5,1,0.01,p.etaT; ...
                     'P3','P3 [kPa]',specs{iP3,4},min(specs{iP3,5},max(p.P1-1,specs{iP3,4}+1)),1,p.P3; ...
                     'V3','V3 [m/s]',1,300,1,p.V3};
            P{end+1} = sec('6. Turbine Efficiency', ...
                ['<div class="eq">T<sub>3,ideal</sub> = T<sub>2</sub> (P<sub>3</sub>/P<sub>2</sub>)<sup>(k-1)/k</sup></div>' ...
                 '<div class="eq">w<sub>ideal</sub> = c<sub>p</sub> (T<sub>2</sub> - T<sub>3,ideal</sub>) + (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000 &nbsp;&nbsp; &eta;<sub>T</sub> = w<sub>actual</sub> / w<sub>ideal</sub></div>' ...
                 '<p>The ideal work has two parts: the enthalpy drop of the gas and the kinetic energy released as the jet slows down. The real turbine delivers only the fraction &eta;<sub>T</sub> of it. ' ...
                 'The undelivered work stays in the gas as heat, so the exhaust is warmer than the ideal case.</p>' ...
                 NozzleTurbineLab.labHtml('tur',defsT,note)]);

            % 7 overall energy conservation
            if o.valid
                Ein = o.sys.Ein;  Wk = o.sys.W;  Eo = o.sys.Eout;
                bars = sprintf(['<p>Energy flow into the system: <b>%.1f kW</b> (mdot (c<sub>p</sub>T<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2000)).</p>' ...
                    '<div class="bar"><div style="width:100%%;background:#3b82f6">in: %.1f kW</div></div>' ...
                    '<div class="bar"><div style="width:%.1f%%;background:#22a152">shaft power: %.1f kW (%.1f%% of inlet energy)</div></div>' ...
                    '<div class="bar"><div style="width:%.1f%%;background:#f59e0b">carried out by the exhaust: %.1f kW</div></div>' ...
                    '<p>shaft power + exhaust = %.1f + %.1f = <b>%.1f kW</b> = energy in. The first law is satisfied.</p>'], ...
                    Ein,Ein,max(min(100*max(Wk,0)/Ein,100),1.5),Wk,100*Wk/Ein,max(min(100*Eo/Ein,100),1.5),Eo,Wk,Eo,Wk+Eo);
            else
                bars = '<p>Set a valid operating point to see the live energy accounting.</p>';
            end
            P{end+1} = sec('7. Overall Energy Conservation and Overall Efficiency', ...
                ['<div class="eq">Power = mdot [ (h<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2000) - (h<sub>3</sub> + V<sub>3</sub><sup>2</sup>/2000) ]</div>' bars ...
                 '<div class="eq">Overall efficiency = actual power / ideal power</div>' ...
                 '<p>The ideal power is what a loss-free expansion from P<sub>1</sub> to P<sub>3</sub> would give (same V<sub>1</sub> and V<sub>3</sub>).</p>' ...
                 '<div class="key"><b>What does the nozzle really do?</b> The turbine energy equation includes the kinetic energy of the entering jet, so the total power for a given P<sub>1</sub> to P<sub>3</sub> is set by the total energy drop of the gas. ' ...
                 'The nozzle does not create energy; it changes how the energy arrives (as a fast jet, which an impulse turbine needs). ' ...
                 'Because the nozzle is not perfect (&eta;<sub>N</sub> &lt; 1) and the turbine efficiency also applies to the jet energy, adding the nozzle slightly <i>reduces</i> power in this model.</div>']);
            % 8 derivations
            cmpTxt = '';
            if p.nozzleOn && p.turbineOn && o.valid
                q8 = p;  q8.nozzleOn = false;  ob = solveNozzleTurbine(q8);
                if ob.valid
                    cmpTxt = sprintf('<p><b>With your settings:</b> the shaft power is <b>%.1f kW</b> with the nozzle ON and would be <b>%.1f kW</b> with the nozzle bypassed.</p>',o.sys.W,ob.sys.W);
                end
            end
            P{end+1} = sec('8. Where the Equations Come From', ...
                ['<h3>Kinetic Energy per Kilogram</h3><p>A kilogram of gas moving at speed V has kinetic energy V<sup>2</sup>/2 joules. Enthalpy and c<sub>p</sub> are in kJ/kg, so we divide by 1000 to get ' ...
                 'V<sup>2</sup>/2000 in kJ/kg. For example, a jet at 400 m/s carries 80 kJ/kg, about the enthalpy that air loses when it cools by 80 K.</p>' ...
                 '<h3>The First Law for a Steady-Flow Device</h3><ol><li>In steady flow, the energy entering with the gas each second plus any heat added equals the energy leaving plus any shaft power: ' ...
                 'mdot (h<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2) + Q = mdot (h<sub>2</sub> + V<sub>2</sub><sup>2</sup>/2) + W.</li>' ...
                 '<li>Divide by mdot to get energy per kilogram.</li><li>Set Q = 0 because the devices are adiabatic. For the nozzle W = 0; for the turbine W is the shaft power produced.</li></ol>' ...
                 '<h3>Enthalpy of an Ideal Gas</h3><p>For an ideal gas with constant specific heats, h = c<sub>p</sub>T, so a temperature change &Delta;T changes the enthalpy by c<sub>p</sub>&Delta;T. ' ...
                 'This turns the energy balance into an equation for temperature.</p>' ...
                 '<h3>The Ideal Exit Temperature</h3><ol><li>A loss-free (reversible and adiabatic) expansion of an ideal gas obeys P v<sup>k</sup> = constant.</li>' ...
                 '<li>Replace v with RT/P to get T<sup>k</sup> P<sup>1-k</sup> = constant.</li>' ...
                 '<li>Between an inlet and an exit state: T<sub>exit,ideal</sub> = T<sub>in</sub> (P<sub>exit</sub>/P<sub>in</sub>)<sup>(k-1)/k</sup>.</li></ol>' ...
                 '<h3>Why Friction Makes the Exhaust Warmer</h3><p>Friction does not destroy energy; it turns ordered motion or work into heat inside the gas. In the nozzle the lost part of the kinetic-energy gain stays as enthalpy, so ' ...
                 'T<sub>2</sub> - T<sub>2,ideal</sub> = (1 - &eta;<sub>N</sub>) &times; ideal KE gain / c<sub>p</sub>. In the turbine the lost work does the same: ' ...
                 'T<sub>3</sub> - T<sub>3,ideal</sub> = (1 - &eta;<sub>T</sub>) &times; w<sub>ideal</sub> / c<sub>p</sub>.</p>' ...
                 '<h3>Why Adding the Nozzle Slightly Reduces Power</h3><p>The nozzle only moves energy from enthalpy to kinetic energy; it creates none. It also adds a loss (&eta;<sub>N</sub> &lt; 1), and the turbine efficiency ' ...
                 '&eta;<sub>T</sub> is then applied to the jet energy as well as to the enthalpy drop, so a little more is lost overall.</p>' cmpTxt ...
                 '<h3>Unit Check</h3><p>Power [kW] = mdot [kg/s] &times; w [kJ/kg]. A velocity in m/s gives V<sup>2</sup>/2 in J/kg; dividing by 1000 gives kJ/kg, the same unit as c<sub>p</sub>&Delta;T (kJ/kg&middot;K &times; K).</p>']);

            % 9 limits
            lr = {'P<sub>1</sub> &gt; P<sub>2</sub> &gt; P<sub>3</sub>','Hard','A gas speeds up or does work only while its pressure falls along the flow. Otherwise the device would have to be a compressor that adds work.','Lower the downstream pressure or raise the upstream pressure.'; ...
                  'Turbine work &ge; 0','Hard','A power-producing turbine cannot consume work. Negative work means the exhaust carries more kinetic energy than the gas can supply.','Lower V<sub>3</sub> or increase the pressure ratio.'; ...
                  'Absolute temperature &gt; 0 K','Hard','The first law cannot remove more energy from the gas than it holds.','Lower V<sub>3</sub>.'; ...
                  'Jet velocity &le; 600 m/s','Design','Very fast jets erode and vibrate blades, and friction losses grow.','Raise P<sub>2</sub> (smaller nozzle pressure drop).'; ...
                  'Turbine inlet temperature &le; 1100 K','Design','Blades creep and crack above their material limit.','Lower T<sub>1</sub> or expand more in the nozzle first.'; ...
                  'Gas temperature &ge; 200 K','Design','Real gases condense and the ideal-gas model fails at very low temperature.','Raise T<sub>1</sub> or reduce the pressure drops.'; ...
                  'Steam stays superheated','Design','Liquid droplets erode blades and invalidate the ideal-gas model.','Raise T<sub>1</sub> or raise P<sub>3</sub>.'; ...
                  'Exhaust pressure &ge; 101.3 kPa','Design','Exhausting below atmospheric pressure needs a condenser or vacuum pump that costs power.','Raise P<sub>3</sub>.'; ...
                  'Turbine pressure ratio &le; 10','Design','One stage cannot handle a very large expansion efficiently.','Raise P<sub>3</sub> or use several stages.'; ...
                  'Flow passage 1 cm to 2 m','Design','Mass conservation (A = mdot / (&rho;V)) would give a passage that is too small or too large to build.','Change the mass flow or velocity.'; ...
                  '&eta;<sub>N</sub> &le; 0.98 and &eta;<sub>T</sub> &le; 0.95','Design','No real machine is loss-free.','Use typical efficiencies.'};
            lt = '<table><tr><th>Constraint</th><th>Type</th><th>Why it exists</th><th>How to correct it</th></tr>';
            for i = 1:size(lr,1)
                lt = [lt '<tr><td>' lr{i,1} '</td><td>' lr{i,2} '</td><td>' lr{i,3} '</td><td>' lr{i,4} '</td></tr>']; %#ok<AGROW>
            end
            P{end+1} = sec('9. Operating Limits and Why They Exist', ...
                ['<p>A <b>hard limit</b> is a physical law. If it is violated the model cannot give an answer, so the drawing shows a red INVALID banner, the last valid results stay on screen, ' ...
                 'and the Warnings &amp; Advice tab explains exactly why the combination is impossible. A <b>design limit</b> is an engineering limit: the numbers are computed, ' ...
                 'but the machine would not be realistic or safe.</p>' lt '</table>']);
            h = NozzleTurbineLab.wrapHtml(P, NozzleTurbineLab.jsBlock(p,g));
        end

        function h = liveCalcHtml(p, o, nm)
            g = o.gas;  cp = g.cp;  R = g.R;  k = g.k;  n = (k-1)/k;
            sel = @NozzleTurbineLab.sel;
            ol  = @(varargin) ['<li>' strjoin(varargin,'</li><li>') '</li>'];
            item = @(q,v,eq,subs,why,dv,sv) ['<details><summary>' q '<span class="v">' v '</span></summary><div class="body"><div class="eq">' eq ...
                '</div><p><b>With your numbers:</b><br><span class="mono">' subs '</span></p><p><b>What it means:</b> ' why '</p>' ...
                sel(isempty(dv),'',['<p><b>Why the equation works:</b></p><ol>' dv '</ol>']) ...
                sel(isempty(sv),'',['<p><b>How sensitive is it?</b> ' sv '</p>']) '</div></details>'];
            P = {sprintf(['<p>Source: <b>%s</b> &nbsp;|&nbsp; Fluid: <b>%s</b> (c<sub>p</sub> = %.4f, R = %.4f kJ/kg&middot;K, k = %.3f, (k-1)/k = %.4f)</p>'], ...
                nm,p.gas,cp,R,k,n)};
            if ~o.valid
                P{end+1} = '<div class="card error"><b>This operating point is invalid, so no calculation is possible.</b> Open the Simulator or Mission page, read the <b>Warnings &amp; Advice</b> tab, and fix the settings.</div>';
                for i = 1:numel(o.issues)
                    P{end+1} = ['<div class="card error"><b>' o.issues(i).title '</b><br>' o.issues(i).detail '<br><b>Why it is impossible:</b> ' ...
                        o.issues(i).consequence '<br><b>Fix:</b> ' o.issues(i).fix '</div>']; %#ok<AGROW>
                end
                h = NozzleTurbineLab.wrapHtml(P,'<script>function tog(o){}</script>');  return
            end
            if p.nozzleOn, p2s = sprintf('%.1f kPa',p.P2); en = sprintf('%.3f',p.etaN); else, p2s = 'bypassed'; en = '-'; end
            if p.turbineOn
                p3s = sprintf('%.1f kPa',p.P3); v3s = sprintf('%.1f m/s',p.V3); et = sprintf('%.3f',p.etaT);
            else
                p3s = 'off'; v3s = '-'; et = '-';
            end
            P{end+1} = ['<h2>Given</h2><table><tr><th>P<sub>1</sub></th><th>T<sub>1</sub></th><th>V<sub>1</sub></th>' ...
                '<th>mdot</th><th>P<sub>2</sub></th><th>&eta;<sub>N</sub></th><th>P<sub>3</sub></th><th>V<sub>3</sub></th>' ...
                '<th>&eta;<sub>T</sub></th></tr><tr>' ...
                sprintf('<td>%.1f kPa</td><td>%.1f K</td><td>%.1f m/s</td><td>%.3f kg/s</td>',p.P1,p.T1,p.V1,p.mdot) ...
                '<td>' p2s '</td><td>' en '</td><td>' p3s '</td><td>' v3s '</td><td>' et '</td></tr></table>'];
            P{end+1} = ['<div class="card info"><b>Click any result below</b> to see the equation, the numbers substituted into it, what it means, ' ...
                '<b>why the equation works</b> (a short derivation) and <b>how sensitive</b> the result is to your inputs.</div>' ...
                '<button onclick="tog(true)">Expand all</button><button onclick="tog(false)">Collapse all</button>'];
            st = @(key,f,getter,lbl,mode,unit) NozzleTurbineLab.sensTxt(p,key,f,getter,lbl,mode,unit);

            P{end+1} = '<h2>Step 1 - Nozzle</h2>';
            if p.nozzleOn
                KE1 = p.V1^2/2000;  KE2 = o.V(2)^2/2000;
                P{end+1} = item('Ideal exit temperature T<sub>2,ideal</sub>',sprintf('%.2f K',o.N.T2i), ...
                    'T<sub>2,ideal</sub> = T<sub>1</sub> (P<sub>2</sub>/P<sub>1</sub>)<sup>(k-1)/k</sup>', ...
                    sprintf('= %.1f &times; (%.1f / %.1f)^%.4f = %.2f K',p.T1,p.P2,p.P1,n,o.N.T2i), ...
                    sprintf(['The coolest the gas could become if the nozzle had no friction. The pressure ratio P2/P1 = %.3f is the only thing that sets ' ...
                    'how far it cools: a bigger pressure drop gives a lower ideal temperature and more energy for the jet.'],p.P2/p.P1), ...
                    ol('The ideal (loss-free) nozzle is reversible and adiabatic. For an ideal gas that means P v<sup>k</sup> = constant.', ...
                       'For an ideal gas v = RT/P. Substituting gives P (RT/P)<sup>k</sup> = constant, which simplifies to T<sup>k</sup> P<sup>1-k</sup> = constant.', ...
                       'Apply this between states 1 and 2 and raise both sides to the power 1/k.', ...
                       sprintf('Result: T<sub>2,ideal</sub> = T<sub>1</sub>(P<sub>2</sub>/P<sub>1</sub>)<sup>(k-1)/k</sup>. For %s the exponent (k-1)/k is %.4f.',g.name,n)), ...
                    st('P2',0.9,@(q) q.N.T2i,'P2','abs','K'));
                P{end+1} = item('Ideal KE gain',sprintf('%.3f kJ/kg',o.N.dKEi), ...
                    'ideal KE gain = c<sub>p</sub> (T<sub>1</sub> - T<sub>2,ideal</sub>)', ...
                    sprintf('= %.4f &times; (%.1f - %.2f) = %.3f kJ/kg',cp,p.T1,o.N.T2i,o.N.dKEi), ...
                    'Energy balance for the nozzle: the enthalpy the gas loses (c<sub>p</sub> times its temperature drop) reappears as kinetic energy.', ...
                    ol('First law for a steady-flow device: mdot (h<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2) + Q = mdot (h<sub>2</sub> + V<sub>2</sub><sup>2</sup>/2) + W.', ...
                       'A nozzle has no moving parts (W = 0), and the gas passes through in milliseconds, far too fast for heat transfer (Q = 0).', ...
                       'So h<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2 = h<sub>2</sub> + V<sub>2</sub><sup>2</sup>/2: the kinetic-energy gain equals the enthalpy lost.', ...
                       'For an ideal gas h = c<sub>p</sub>T, so KE gain = c<sub>p</sub>(T<sub>1</sub> - T<sub>2</sub>). The ideal nozzle uses T<sub>2,ideal</sub>.'), ...
                    st('P2',0.9,@(q) q.N.dKEi,'P2','pct','kJ/kg'));
                P{end+1} = item('Actual KE gain',sprintf('%.3f kJ/kg',o.N.dKE), ...
                    'KE gain = &eta;<sub>N</sub> &times; ideal KE gain', ...
                    sprintf('= %.3f &times; %.3f = %.3f kJ/kg',p.etaN,o.N.dKEi,o.N.dKE), ...
                    sprintf(['Friction means only %.0f%% of the ideal gain is achieved. The other %.2f kJ/kg stays in the gas as heat, which is why ' ...
                    'T<sub>2</sub> is warmer than T<sub>2,ideal</sub>.'],100*p.etaN,o.N.dKEi-o.N.dKE), ...
                    ol('Nozzle efficiency is defined as actual KE gain divided by ideal KE gain: &eta;<sub>N</sub> = KE gain / ideal KE gain.', ...
                       'Solving for the actual gain: KE gain = &eta;<sub>N</sub> &times; ideal KE gain.', ...
                       sprintf('Friction turns the missing %.2f kJ/kg of ordered motion into random thermal motion, which is heat in the gas.',o.N.dKEi-o.N.dKE)), ...
                    st('etaN',0.9,@(q) q.N.dKE,'the nozzle efficiency','pct','kJ/kg'));
                P{end+1} = item('Exit velocity V<sub>2</sub>',sprintf('%.2f m/s',o.V(2)), ...
                    'V<sub>2</sub> = &radic;( V<sub>1</sub><sup>2</sup> + 2000 &times; KE gain )', ...
                    sprintf('= sqrt(%.1f^2 + 2000 &times; %.3f) = %.2f m/s',p.V1,o.N.dKE,o.V(2)), ...
                    'Kinetic energy per kg is V<sup>2</sup>/2000 (in kJ/kg, with V in m/s), so KE<sub>2</sub> = KE<sub>1</sub> + KE gain gives the exit speed.', ...
                    ol('The kinetic energy of 1 kg moving at speed V is V<sup>2</sup>/2 joules (V in m/s).', ...
                       'Enthalpy and c<sub>p</sub> are in kJ/kg, so divide by 1000: KE = V<sup>2</sup>/2000 in kJ/kg.', ...
                       sprintf('KE<sub>1</sub> = %.1f<sup>2</sup>/2000 = %.3f kJ/kg, so KE<sub>2</sub> = KE<sub>1</sub> + KE gain = %.3f kJ/kg.',p.V1,KE1,KE2), ...
                       'Solve KE<sub>2</sub> = V<sub>2</sub><sup>2</sup>/2000 for V<sub>2</sub>: V<sub>2</sub> = &radic;(2000 &times; KE<sub>2</sub>).'), ...
                    [st('P2',0.9,@(q) q.V(2),'P2','pct','m/s') ' ' st('etaN',0.9,@(q) q.V(2),'the nozzle efficiency','pct','m/s')]);
                P{end+1} = item('Exit temperature T<sub>2</sub>',sprintf('%.2f K',o.T(2)), ...
                    'T<sub>2</sub> = T<sub>1</sub> - KE gain / c<sub>p</sub>', ...
                    sprintf('= %.1f - %.3f / %.4f = %.2f K',p.T1,o.N.dKE,cp,o.T(2)), ...
                    sprintf(['The gas cooled by %.2f K. The nozzle is adiabatic with no work, so the total h + V<sup>2</sup>/2000 is the same at both ends: ' ...
                    '%.2f kJ/kg.'],p.T1-o.T(2),cp*p.T1+p.V1^2/2000), ...
                    ol('From the nozzle energy balance: c<sub>p</sub>T<sub>1</sub> + KE<sub>1</sub> = c<sub>p</sub>T<sub>2</sub> + KE<sub>2</sub>.', ...
                       'Rearranging: T<sub>2</sub> = T<sub>1</sub> - (KE<sub>2</sub> - KE<sub>1</sub>)/c<sub>p</sub> = T<sub>1</sub> - KE gain / c<sub>p</sub>.', ...
                       sprintf('Compared with the ideal case, T<sub>2</sub> - T<sub>2,ideal</sub> = (1 - &eta;<sub>N</sub>) &times; ideal KE gain / c<sub>p</sub> = %.2f K: friction leaves the gas warmer than ideal.',(1-p.etaN)*o.N.dKEi/cp)), ...
                    st('etaN',0.9,@(q) q.T(2),'the nozzle efficiency','abs','K'));
                P{end+1} = item('Exit area A<sub>2</sub>',sprintf('%.3f cm<sup>2</sup>',o.A(2)*1e4), ...
                    'A<sub>2</sub> = mdot / (&rho;<sub>2</sub> V<sub>2</sub>), &nbsp; &rho;<sub>2</sub> = P<sub>2</sub> / (R T<sub>2</sub>)', ...
                    sprintf('&rho;<sub>2</sub> = %.1f/(%.4f &times; %.2f) = %.4f kg/m3<br>A<sub>2</sub> = %.3f/(%.4f &times; %.2f) = %.3f cm2', ...
                    p.P2,R,o.T(2),o.rho(2),p.mdot,o.rho(2),o.V(2),o.A(2)*1e4), ...
                    'Mass conservation fixes the flow area. The nozzle must be shaped so that the faster, lower-pressure gas still passes the same mass flow.', ...
                    ol('In steady flow the same mass passes every cross-section each second: mdot = &rho; A V.', ...
                       'The ideal-gas law gives the density at the exit: &rho;<sub>2</sub> = P<sub>2</sub>/(R T<sub>2</sub>).', ...
                       'Solve for the area: A<sub>2</sub> = mdot / (&rho;<sub>2</sub> V<sub>2</sub>). Gas that is thinner (low &rho;) needs more area; faster gas needs less.'), '');
            else
                P{end+1} = '<div class="note">Nozzle is OFF (straight duct): state 2 = state 1, no expansion.</div>';
            end

            P{end+1} = '<h2>Step 2 - Turbine</h2>';
            if p.turbineOn
                P{end+1} = item('Ideal exit temperature T<sub>3,ideal</sub>',sprintf('%.2f K',o.Tb.T3i), ...
                    'T<sub>3,ideal</sub> = T<sub>2</sub> (P<sub>3</sub>/P<sub>2</sub>)<sup>(k-1)/k</sup>', ...
                    sprintf('= %.2f &times; (%.1f / %.1f)^%.4f = %.2f K',o.T(2),p.P3,o.P(2),n,o.Tb.T3i), ...
                    sprintf('The coldest the turbine exhaust could be with no losses. The pressure ratio P3/P2 = %.3f sets the temperature drop.',p.P3/o.P(2)), ...
                    ol('The ideal turbine is also reversible and adiabatic, so the same relation P v<sup>k</sup> = constant (T<sup>k</sup> P<sup>1-k</sup> = constant) applies.', ...
                       'Applied between the turbine inlet (state 2) and exit (state 3): T<sub>3,ideal</sub> = T<sub>2</sub>(P<sub>3</sub>/P<sub>2</sub>)<sup>(k-1)/k</sup>.'), ...
                    st('P3',0.9,@(q) q.Tb.T3i,'P3','abs','K'));
                P{end+1} = item('Ideal work w<sub>ideal</sub>',sprintf('%.3f kJ/kg',o.Tb.wi), ...
                    'w<sub>ideal</sub> = c<sub>p</sub> (T<sub>2</sub> - T<sub>3,ideal</sub>) + (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000', ...
                    sprintf('= %.4f &times; %.2f + %.3f = %.3f + %.3f = %.3f kJ/kg',cp,o.T(2)-o.Tb.T3i,o.Tb.dKEin,cp*(o.T(2)-o.Tb.T3i),o.Tb.dKEin,o.Tb.wi), ...
                    ['Two sources of work: the gas cools (enthalpy drop) and the jet slows from V<sub>2</sub> to V<sub>3</sub> (kinetic energy released). ' ...
                     'This is where the jet energy made by the nozzle is used.'], ...
                    ol('First law for the turbine (Q = 0): w = (h<sub>2</sub> + KE<sub>2</sub>) - (h<sub>3</sub> + KE<sub>3</sub>), where w is the work per kg of gas.', ...
                       'With h = c<sub>p</sub>T and KE = V<sup>2</sup>/2000: w = c<sub>p</sub>(T<sub>2</sub> - T<sub>3</sub>) + (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000.', ...
                       'For the ideal turbine use the ideal exit temperature T<sub>3,ideal</sub>.', ...
                       'The first term is the enthalpy the gas loses by cooling; the second is the kinetic energy given up as the jet slows. Both become shaft work.'), ...
                    st('P3',0.9,@(q) q.Tb.wi,'P3','pct','kJ/kg'));
                P{end+1} = item('Actual work w',sprintf('%.3f kJ/kg',o.Tb.wa), ...
                    'w = &eta;<sub>T</sub> &times; w<sub>ideal</sub>', ...
                    sprintf('= %.3f &times; %.3f = %.3f kJ/kg',p.etaT,o.Tb.wi,o.Tb.wa), ...
                    sprintf('The missing (1 - &eta;<sub>T</sub>) &times; w<sub>ideal</sub> = %.2f kJ/kg is lost to friction and stays in the gas as heat.',o.Tb.wi-o.Tb.wa), ...
                    ol('Turbine efficiency is the ratio of actual to ideal work: &eta;<sub>T</sub> = w / w<sub>ideal</sub>.', ...
                       'Solving: w = &eta;<sub>T</sub> &times; w<sub>ideal</sub>.', ...
                       'The remaining (1 - &eta;<sub>T</sub>) w<sub>ideal</sub> is dissipated by friction and turbulence and stays in the gas as heat.'), ...
                    st('etaT',0.9,@(q) q.Tb.wa,'the turbine efficiency','pct','kJ/kg'));
                P{end+1} = item('Exit temperature T<sub>3</sub>',sprintf('%.2f K',o.T(3)), ...
                    'T<sub>3</sub> = T<sub>2</sub> + [ (V<sub>2</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000 - w ] / c<sub>p</sub>', ...
                    sprintf('= %.2f + (%.3f - %.3f) / %.4f = %.2f K',o.T(2),o.Tb.dKEin,o.Tb.wa,cp,o.T(3)), ...
                    'Energy balance on the turbine: whatever energy is not taken out as shaft work leaves with the gas, so a less efficient turbine has a warmer exhaust.', ...
                    ol('Apply the first law again, now with the actual work: c<sub>p</sub>T<sub>2</sub> + KE<sub>2</sub> = c<sub>p</sub>T<sub>3</sub> + KE<sub>3</sub> + w.', ...
                       'Solve for T<sub>3</sub>: T<sub>3</sub> = T<sub>2</sub> + [(KE<sub>2</sub> - KE<sub>3</sub>) - w] / c<sub>p</sub>.', ...
                       sprintf('Compared with the ideal case, T<sub>3</sub> - T<sub>3,ideal</sub> = %.1f K: the work that was not delivered appears as heat.',o.T(3)-o.Tb.T3i)), ...
                    st('etaT',0.9,@(q) q.T(3),'the turbine efficiency','abs','K'));
                P{end+1} = item('Turbine power',sprintf('%.2f kW',o.sys.W), ...
                    'Power = mdot &times; w', sprintf('= %.3f &times; %.3f = %.2f kW',p.mdot,o.Tb.wa,o.sys.W), ...
                    'This is the shaft power. With an ideal generator it is also the electrical power produced.', ...
                    ol('w is the work per kilogram of gas (kJ/kg) and mdot is the number of kilograms per second.', ...
                       'kJ/kg &times; kg/s = kJ/s = kW, so power = mdot &times; w.'), ...
                    [st('mdot',1.1,@(q) q.sys.W,'the mass flow','pct','kW') ' ' st('P3',0.9,@(q) q.sys.W,'P3','pct','kW')]);
            else
                P{end+1} = '<div class="note">Turbine is OFF: no work is extracted, state 3 = state 2.</div>';
            end

            P{end+1} = '<h2>Step 3 - System Results</h2>';
            if isnan(o.sys.etaOv), es = 'n/a'; else, es = sprintf('%.2f %%',100*o.sys.etaOv); end
            if p.turbineOn
                P{end+1} = item('Ideal power',sprintf('%.2f kW',o.sys.Wideal), ...
                    'ideal power = mdot [ c<sub>p</sub> (T<sub>1</sub> - T<sub>1</sub>(P<sub>3</sub>/P<sub>1</sub>)<sup>(k-1)/k</sup>) + (V<sub>1</sub><sup>2</sup> - V<sub>3</sub><sup>2</sup>)/2000 ]', ...
                    sprintf('loss-free expansion from P1 = %.1f kPa to P3 = %.1f kPa gives %.2f kW',o.P(1),o.P(3),o.sys.Wideal), ...
                    'The most power any nozzle + turbine could produce between these two pressures.', ...
                    ol('The best possible nozzle + turbine in series is one loss-free expansion from P<sub>1</sub> to P<sub>3</sub>.', ...
                       'Its exit temperature follows the same ideal relation: T<sub>3,ideal</sub> = T<sub>1</sub>(P<sub>3</sub>/P<sub>1</sub>)<sup>(k-1)/k</sup>.', ...
                       'The first law with the same inlet and exit velocities then gives the ideal work, and multiplying by the mass flow gives the ideal power.'), '');
                P{end+1} = item('Overall efficiency',es,'overall efficiency = actual power / ideal power', ...
                    sprintf('= %.2f / %.2f',o.sys.W,o.sys.Wideal), ...
                    'Combines the losses of both devices into one number.', ...
                    ol('It compares what you actually get with what a loss-free machine would give between the same two pressures.', ...
                       'Losses in the nozzle and in the turbine both reduce the actual power, so the overall efficiency reflects both.'), ...
                    st('etaN',0.9,@(q) 100*q.sys.etaOv,'the nozzle efficiency','abs','percentage points'));
            end
            P{end+1} = item('Energy balance check',sprintf('%.3f kW',o.sys.Ein-o.sys.Eout), ...
                'energy in - energy out = shaft power', ...
                sprintf('mdot [(c<sub>p</sub>T<sub>1</sub> + V<sub>1</sub><sup>2</sup>/2000) - (c<sub>p</sub>T<sub>3</sub> + V<sub>3</sub><sup>2</sup>/2000)] = %.3f - %.3f = %.3f kW (turbine power = %.3f kW)', ...
                o.sys.Ein,o.sys.Eout,o.sys.Ein-o.sys.Eout,o.sys.W), ...
                'The first law: every kilowatt that does not leave as shaft power leaves with the gas.', ...
                ol('The energy entering with the gas each second is mdot (h<sub>1</sub> + KE<sub>1</sub>).', ...
                   'It can leave only as shaft power or as energy still carried by the exhaust gas, mdot (h<sub>3</sub> + KE<sub>3</sub>).', ...
                   'So energy in - energy out must equal the shaft power. This is the first law applied to the whole system.'), '');

            % relationship table
            KE = o.V.^2/2000;  hh = cp*o.T;
            tbl = ['<table><tr><th>Station</th><th>P [kPa]</th><th>T [K]</th><th>h = c<sub>p</sub>T [kJ/kg]</th><th>KE = V<sup>2</sup>/2000 [kJ/kg]</th><th>h + KE [kJ/kg]</th></tr>'];
            nmS = {'1 nozzle inlet','2 nozzle exit / turbine inlet','3 turbine exit'};
            for i = 1:3
                tbl = [tbl sprintf('<tr><td>%s</td><td>%.1f</td><td>%.1f</td><td>%.2f</td><td>%.2f</td><td><b>%.2f</b></td></tr>', ...
                    nmS{i},o.P(i),o.T(i),hh(i),KE(i),hh(i)+KE(i))]; %#ok<AGROW>
            end
            tbl = [tbl '</table>'];
            P{end+1} = ['<details open><summary>How Pressure, Temperature, Enthalpy, Kinetic Energy, and Work Connect</summary><div class="body">' tbl ...
                sprintf(['<ul><li><b>Pressure drop causes the other changes:</b> it sets the ideal temperature drop, which sets the energy available.</li>' ...
                '<li><b>Nozzle:</b> h + KE is the same at stations 1 and 2 (%.2f and %.2f kJ/kg); enthalpy falls by %.2f kJ/kg and kinetic energy rises by %.2f kJ/kg.</li>' ...
                '<li><b>Turbine:</b> h + KE falls from %.2f to %.2f kJ/kg, a drop of %.2f kJ/kg. That is exactly the work taken out per kg (w = %.2f kJ/kg).</li></ul>'], ...
                hh(1)+KE(1),hh(2)+KE(2),hh(1)-hh(2),KE(2)-KE(1),hh(2)+KE(2),hh(3)+KE(3),hh(2)+KE(2)-hh(3)-KE(3),o.Tb.wa) '</div></details>'];

            h = NozzleTurbineLab.wrapHtml(P,'<script>function tog(o){var d=document.querySelectorAll("details");for(var i=0;i<d.length;i++){d[i].open=o;}}</script>');
        end

        function s = sensTxt(p, key, f, getter, lbl, mode, unit)
            s = '';
            q = p;  q.(key) = p.(key)*f;
            o0 = solveNozzleTurbine(p);  o1 = solveNozzleTurbine(q);
            if ~(o0.valid && o1.valid), return; end
            a = getter(o0);  b = getter(o1);
            if isnan(a) || isnan(b), return; end
            chg = sprintf('%s %s by %.0f%%',lbl,NozzleTurbineLab.sel(f>1,'increased','decreased'),100*abs(f-1));
            if strcmp(mode,'pct')
                s = sprintf('If %s, this result would %s by %.1f%% (from %.4g to %.4g %s).',chg,NozzleTurbineLab.sel(b>=a,'rise','fall'), ...
                    100*abs(b-a)/max(abs(a),eps),a,b,unit);
            else
                s = sprintf('If %s, this result would %s by %.2f %s (from %.4g to %.4g).',chg,NozzleTurbineLab.sel(b>=a,'rise','fall'),abs(b-a),unit,a,b);
            end
        end
    end
end
