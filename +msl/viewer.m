function fig = viewer(initialFile)
% Native MATLAB UI. Only 'doc' holds the currently displayed source pixels.
reader = []; series = {}; current = 0; doc = []; pts = [];
busy = false; playing = false; lineHandle = []; barHandles = gobjects(0);
navy = [0.065 0.125 0.18]; ink = [0.10 0.19 0.25]; muted = [0.30 0.38 0.45];
teal = [0.00 0.40 0.41]; cyan = [0.39 0.93 0.83]; pale = [0.94 0.96 0.97];
white = [1 1 1]; screen = get(groot,'ScreenSize');
w = min(1460,max(980,screen(3)-80)); h = min(940,max(680,screen(4)-105));
fig = uifigure('Name','MicroScope Lab  |  0.1.1', ...
    'Position',[max(1,(screen(3)-w)/2) max(30,(screen(4)-h)/2) w h], ...
    'Color',pale,'Visible','off','CloseRequestFcn',@closeApp);
root = layoutGrid(fig,{54,'1x',30},{'1x'},pale,0,0);
top = layoutGrid(root,{'1x'},{187,130,177,'1x',54},navy,10,10);
label(top,'MicroScope Lab',19,white,'bold');
button(top,'Открыть EMD…',@chooseFile,teal,white);
copyButton = button(top,'Сохранить копию EMD…',@copyEMD,[.15 .28 .36],white);
copyButton.Tag = 'saveEMD'; copyButton.Enable = 'off';
filename = label(top,'Velox v9   /   STEM',13,[.77 .86 .91],'normal');
label(top,'0.1.1',12,cyan,'bold');
body = layoutGrid(root,{'1x'},{'1x',324},pale,8,8);
left = layoutGrid(body,{32,'1x',34,32},{'1x'},navy,8,6);
row = layoutGrid(left,{'1x'},{'1x',88,86},navy,0,6);
datasets = uidropdown(row,'Items',{'Выберите файл'},'Enable','off', ...
    'ValueChangedFcn',@selectDataset,'Tag','datasets');
button(row,'Структура',@showTree,[.17 .26 .33],white);
button(row,'Вписать',@fitImage,[.17 .26 .33],white);
ax = uiaxes(left,'Color',navy,'XColor','none','YColor','none', ...
    'XTick',[],'YTick',[],'YDir','reverse','Box','off','DataAspectRatio',[1 1 1]);
ax.Layout.Row = 2; ax.Layout.Column = 1;
ax.NextPlot = 'add'; colormap(ax,gray(256));
im = image(ax,'CData',zeros(2),'CDataMapping','scaled','Visible','off', ...
    'ButtonDownFcn',@pick,'Tag','frameImage');
ax.XLim = [0 1]; ax.YLim = [0 1]; ax.CLim = [0 1];
welcome = text(ax,.5,.5,{'Откройте файл Velox EMD',' ','Кадры читаются по одному. Исходный файл остаётся без изменений.'}, ...
    'HorizontalAlignment','center','Color',[.80 .87 .89],'FontSize',13,'Interpreter','none');
% Keep listeners alive in figure-owned app data.
lx = addlistener(ax,'XLim','PostSet',@rebar);
ly = addlistener(ax,'YLim','PostSet',@rebar);
setappdata(fig,'ScaleListeners',{lx,ly});
nav = layoutGrid(left,{'1x'},{40,40,'1x',65,58,66},navy,0,6);
button(nav,'‹',@(~,~) step(-1),[.17 .26 .33],white);
button(nav,'›',@(~,~) step(1),[.17 .26 .33],white);
slider = uislider(nav,'Limits',[1 2],'Value',1,'MajorTicks',[],'MinorTicks',[], ...
    'Enable','off','ValueChangedFcn',@seek,'Tag','slider');
number = uieditfield(nav,'numeric','Limits',[1 Inf],'Value',1,'RoundFractionalValues','on', ...
    'ValueChangedFcn',@seek,'Enable','off','Tag','frameNumber');
total = label(nav,'/  —',13,white,'normal');
playButton = button(nav,'Пуск',@togglePlay,teal,white);
levels = layoutGrid(left,{'1x'},{46,'1x',38,'1x',62,95},navy,0,5);
label(levels,'Мин.',12,white,'normal');
low = uieditfield(levels,'numeric','ValueChangedFcn',@changeLevels);
label(levels,'Макс.',12,white,'normal');
high = uieditfield(levels,'numeric','Value',1,'ValueChangedFcn',@changeLevels);
button(levels,'Авто',@autoLevels,[.17 .26 .33],white);
lock = uicheckbox(levels,'Text','Фикс. окно','FontColor',white,'Value',true);
right = layoutGrid(body,{79,'1x',159},{'1x'},white,8,6);
summary = layoutGrid(right,{21,20,20},{'1x'},white,2,3);
desc = label(summary,'Сведения о кадре',14,ink,'bold');
scan = label(summary,'Размер и тип данных',12,muted,'normal');
field = label(summary,'Поле зрения',12,teal,'bold');
tabs = uitabgroup(right);
calTab = uitab(tabs,'Title','Калибровка');
metaTab = uitab(tabs,'Title','Метаданные');
tabs.SelectionChangedFcn = @showMeta;
cal = layoutGrid(calTab,{18,34,18,29,29,30,20,30,30,32,26},{'1x'},white,8,5);
cal.Scrollable = 'on';
label(cal,'ИЗ ФАЙЛА  ·  X × Y',11,muted,'bold');
origin = label(cal,'—',13,ink,'normal'); origin.WordWrap = 'on';
label(cal,'РАБОЧИЙ ШАГ НА ПИКСЕЛЬ',11,muted,'bold');
edit = layoutGrid(cal,{'1x'},{12,'1x',12,'1x',65},white,0,4);
label(edit,'X',12,muted,'bold');
px = uieditfield(edit,'numeric','Value',1,'ValueDisplayFormat','%.9g','Tag','pixelX');
label(edit,'Y',12,muted,'bold');
py = uieditfield(edit,'numeric','Value',1,'ValueDisplayFormat','%.9g','Tag','pixelY');
units = uidropdown(edit,'Items',{'pm','Å','nm','µm','mm','m','1/Å','1/nm','1/µm','1/m'}, ...
    'ItemsData',msl.Calibration.units(),'Value','nm','ValueChangedFcn',@changeUnit);
scope = uidropdown(cal,'Items',{'Только текущий кадр','Вся выбранная серия'},'Tag','calScope');
buttons = layoutGrid(cal,{'1x'},{'1x','1x'},white,0,6);
button(buttons,'Применить',@applyManual,teal,white);
button(buttons,'Из файла',@resetCalibration,pale,ink);
label(cal,'ПО ИЗВЕСТНОМУ РАССТОЯНИЮ',11,muted,'bold');
tools = layoutGrid(cal,{'1x'},{'1x',82},white,0,6);
pickButton = uibutton(tools,'state','Text','Указать две точки','ValueChangedFcn',@startPoints);
button(tools,'Очистить',@clearPoints,pale,ink);
pointRow = layoutGrid(cal,{'1x'},{'1x',70,64},white,0,4);
label(pointRow,'Расстояние',12,ink,'normal');
known = uieditfield(pointRow,'numeric','Value',1);
knownUnit = label(pointRow,'nm',13,teal,'bold');
refRow = layoutGrid(cal,{'1x'},{'1x',108},white,0,5);
ratio = uicheckbox(refRow,'Text','Сохранить Y/X','Value',true);
button(refRow,'По точкам',@applyPoints,teal,white);
measurement = label(cal,'Две точки задают один масштаб.',11,muted,'normal');
metaGrid = layoutGrid(metaTab,{28,'1x'},{'1x'},white,5,6);
search = uieditfield(metaGrid,'text','Placeholder','Поиск по ключу или значению…','ValueChangedFcn',@showMeta);
metadata = uitextarea(metaGrid,'Editable','off','FontName','Consolas','FontSize',12, ...
    'Value',{'JSON текущего кадра'},'Tag','metadata');
exp = layoutGrid(right,{18,29,29,22,32},{'1x'},white,2,5);
label(exp,'ЭКСПОРТ  ·  НОВАЯ ПАПКА',11,muted,'bold');
format = uidropdown(exp,'Items',{'TIFF  ·  исходные значения','BigTIFF  ·  исходные значения', ...
    'RAW + JSON  ·  исходные значения','PNG  ·  исходные uint8 / uint16', ...
    'PNG  ·  вид, 8 бит','JPEG  ·  вид, 8 бит, с потерями'}, ...
    'ItemsData',{'tiff','bigtiff','raw','png','png-view','jpeg'},'Tag','format');
exportScope = uidropdown(exp,'Items',{'Текущий кадр','Вся выбранная серия'},'Tag','exportScope');
metaCheck = uicheckbox(exp,'Text','Добавить полный JSON эксперимента','Value',false,'FontSize',12);
button(exp,'Экспортировать…',@exportData,teal,white);
footer = layoutGrid(root,{'1x'},{'1x'},pale,4,0);
status = label(footer,'Файл EMD открывается только для чтения.',12,ink,'normal');
fig.Visible = 'on';
if ~isempty(initialFile), loadFile(initialFile); end

    function chooseFile(~,~)
        if busy, return; end
        stopPlay();
        [name,folder] = uigetfile({'*.emd','Velox EMD (*.emd)';'*.*','Все файлы'});
        if isequal(name,0), return; end
        if confirmDiscard(), loadFile(fullfile(folder,name)); end
    end
    function yes = confirmDiscard()
        yes = true;
        if ~isempty(series) && any(cellfun(@(s) s.edited(),series))
            answ = uiconfirm(fig,'Рабочая калибровка хранится в сеансе. Отбросить изменения?', ...
                'Калибровка','Options',{'Отбросить','Отмена'},'DefaultOption',2,'CancelOption',2);
            yes = strcmp(answ,'Отбросить');
        end
    end
    function closeApp(~,~)
        if busy, return; end
        stopPlay();
        if confirmDiscard(), delete(fig); end
    end
    function loadFile(path)
        try
            r = msl.VeloxReader(path);
            list = cell(1,numel(r.Catalog)); names = list;
            for i=1:numel(list)
                list{i} = r.series(i); d = r.Catalog(i);
                names{i} = sprintf('%d   %s    ·    %d × %d    ·    %d кадр.',i,d.label,d.width,d.height,d.count);
            end
            first = list{1}.frame(1);
            reader = r; series = list; current = 1;
            [~,base,suffix] = fileparts(path);
            filename.Text = [base suffix]; filename.Tooltip = r.File;
            datasets.Items = names; datasets.Value = names{1}; datasets.Enable = 'on';
            beginSeries(first); copyButton.Enable = 'on';
            if ~isempty(r.Notes), uialert(fig,strjoin(r.Notes,newline),'Замечания по файлу','Icon','warning'); end
        catch e
            fail(e);
        end
    end
    function selectDataset(~,~)
        if busy || isempty(reader), return; end
        stopPlay();
        i = find(strcmp(datasets.Items,datasets.Value),1);
        try
            next = series{i}.frame(1); current = i; beginSeries(next);
        catch e
            datasets.Value = datasets.Items{current}; fail(e);
        end
    end
    function beginSeries(first)
        d = series{current}.Descriptor;
        count = d.count; on = 'off'; if count>1, on = 'on'; end
        number.Value = 1; number.Limits = [1 max(count,2)]; number.Enable = on;
        slider.Value = 1; slider.Limits = [1 max(count,2)]; slider.Enable = on;
        total.Text = sprintf('/  %d',count); playButton.Enable = on;
        scope.Value = scope.Items{1}; exportScope.Value = exportScope.Items{1};
        search.Value = ''; clearPoints(); doc = first;
        welcome.Visible = 'off';
        im.CData = first.Pixels; im.XData = [1 d.width]; im.YData = [1 d.height]; im.Visible = 'on';
        fitImage(); paint(true);
    end
    function seek(src,~)
        if isempty(doc) || busy, return; end
        stopPlay(); jump(round(src.Value));
    end
    function step(delta)
        if isempty(doc) || busy, return; end
        stopPlay(); jump(doc.Index+delta);
    end
    function jump(k)
        k = min(max(1,k),series{current}.Descriptor.count);
        try
            next = series{current}.frame(k);
            clearPoints(); doc = next; paint(~lock.Value);
        catch e
            stopPlay(); number.Value = doc.Index; slider.Value = doc.Index; fail(e);
        end
    end
    function togglePlay(~,~)
        if isempty(doc) || busy || series{current}.Descriptor.count<2, return; end
        if playing, stopPlay(); return; end
        playing = true; playButton.Text = 'Стоп';
        if doc.Index==series{current}.Descriptor.count, jump(1); end
        while isvalid(fig) && playing && doc.Index<series{current}.Descriptor.count
            pause(0.12);
            if isvalid(fig) && playing, jump(doc.Index+1); end
        end
        if isvalid(fig), stopPlay(); end
    end
    function stopPlay()
        playing = false; playButton.Text = 'Пуск';
    end
    function paint(adjust)
        a = doc.Pixels; d = series{current}.Descriptor;
        im.CData = a; number.Value = doc.Index; slider.Value = doc.Index;
        if adjust, autoLevels(); end
        desc.Text = sprintf('%d × %d   ·   %s   ·   %s',d.width,d.height,d.type,strrep(d.operation,'Operation',''));
        desc.Tooltip = d.path;
        try
            m = doc.Metadata;
            scan.Text = sprintf('%.5g kV    ·    %.6g µs/px    ·    %.7g s/frame', ...
                str2double(string(m.Optics.AccelerationVoltage))/1000, ...
                str2double(string(m.Scan.DwellTime))*1e6,str2double(string(m.Scan.FrameTime)));
            scan.Tooltip = 'Параметры сканирования из метаданных, включая производные наборы';
        catch
            scan.Text = 'Параметры сканирования не указаны';
        end
        c = doc.Calibration; o = doc.Original;
        origin.Text = scaleText(o);
        if strcmp(c.unit,'px')
            px.Value = 0; py.Value = 0; units.Value = 'nm';
            field.Text = 'Масштаб неизвестен. Задайте вручную.';
            ax.DataAspectRatio = [1 1 1];
        else
            px.Value = c.x; py.Value = c.y; units.Value = c.unit;
            field.Text = sprintf('%.7g × %.7g %s    ·    %s',c.x*d.width,c.y*d.height,pretty(c.unit),c.source);
            ax.DataAspectRatio = [1 c.x/c.y 1];
        end
        knownUnit.Text = pretty(units.Value);
        showMeta(); rebar(); updateMeasure();
        status.Text = sprintf('Кадр %d   ·   %s   ·   Диапазон интенсивностей   %.8g … %.8g', ...
            doc.Index,scaleText(c),double(min(a(:))),double(max(a(:))));
        if ~isempty(doc.MetadataIssue), status.Text = ['Метаданные недоступны. ' doc.MetadataIssue]; end
    end
    function showMeta(varargin)
        if isempty(doc) || ~isequal(tabs.SelectedTab,metaTab), return; end
        rows = string(msl.metadataRows(doc.Metadata));
        if ~isempty(doc.MetadataIssue), rows = string(doc.MetadataIssue); end
        if ~isempty(search.Value), rows = rows(contains(rows,search.Value,'IgnoreCase',true)); end
        if isempty(rows), rows = "Совпадений нет"; end
        metadata.Value = cellstr(rows);
    end
    function fitImage(varargin)
        if isempty(doc), return; end
        [ny,nx] = size(doc.Pixels);
        ax.XLim = [0.5 nx+.5]; ax.YLim = [0.5 ny+.5]; rebar();
    end
    function autoLevels(varargin)
        if isempty(doc), return; end
        lim = msl.contrast(doc.Pixels);
        ax.CLim = lim; low.Value = lim(1); high.Value = lim(2);
    end
    function changeLevels(~,~)
        if low.Value>=high.Value || ~all(isfinite([low.Value high.Value]))
            low.Value = ax.CLim(1); high.Value = ax.CLim(2);
            status.Text = 'Минимум должен быть меньше максимума.'; return
        end
        ax.CLim = [low.Value high.Value]; lock.Value = true;
    end
    function rebar(varargin)
        if isempty(doc) || ~isvalid(ax) || ~isvalid(fig) || strcmp(fig.BeingDeleted,'on'), return; end
        delete(barHandles(isgraphics(barHandles))); barHandles = gobjects(0);
        c = doc.Calibration;
        if strcmp(c.unit,'px'), return; end
        xx = ax.XLim; yy = ax.YLim; target = .22*diff(xx)*c.x;
        if ~isfinite(target) || target<=0, return; end
        decade = 10^floor(log10(target));
        nice = [1 2 5 10]*decade; len = max(nice(nice<=target));
        if isempty(len), return; end
        x = xx(1)+.05*diff(xx); y = yy(2)-.055*diff(yy);
        a = [x x+len/c.x];
        barHandles(1) = line(ax,a,[y y],'Color','k','LineWidth',6,'HitTest','off','PickableParts','none');
        barHandles(2) = line(ax,a,[y y],'Color','w','LineWidth',3,'HitTest','off','PickableParts','none');
        barHandles(3) = text(ax,x,y-.025*diff(yy),sprintf('%.5g %s',len,pretty(c.unit)), ...
            'Color','w','BackgroundColor','k','Margin',2,'VerticalAlignment','bottom', ...
            'Interpreter','none','HitTest','off','PickableParts','none');
    end
    function changeUnit(~,ev)
        try
            c = msl.Calibration.make(px.Value,py.Value,ev.PreviousValue);
            c = msl.Calibration.convert(c,units.Value);
            px.Value = c.x; py.Value = c.y;
            status.Text = 'Шаг пересчитан. Проверьте значения и нажмите «Применить».';
        catch
            status.Text = 'Укажите новый шаг или используйте две точки. Проверьте единицы расстояния.';
            px.Value = 0; py.Value = 0;
        end
        knownUnit.Text = pretty(units.Value);
    end
    function applyManual(~,~)
        if isempty(doc) || busy, return; end
        try
            saveScale(msl.Calibration.make(px.Value,py.Value,units.Value));
        catch e
            fail(e);
        end
    end
    function resetCalibration(~,~)
        if isempty(doc) || busy, return; end
        try
            saveScale([]);
        catch e
            fail(e);
        end
    end
    function saveScale(c)
        stopPlay();
        ix = doc.Index; s = series{current};
        if strcmp(scope.Value,scope.Items{2}) && s.Descriptor.count>1
            answer = uiconfirm(fig,sprintf('Изменить калибровку всех кадров (%d) этой серии?',s.Descriptor.count), ...
                'Вся серия','Options',{'Применить','Отмена'},'DefaultOption',2,'CancelOption',2);
            if ~strcmp(answer,'Применить'), return; end
            ix = 1:s.Descriptor.count;
        end
        s.setCalibration(ix,c);
        doc = s.frame(doc.Index); paint(false);
    end
    function startPoints(~,~)
        if isempty(doc), pickButton.Value = false; return; end
        stopPlay();
        if pickButton.Value
            clearPoints(); pickButton.Value = true;
            status.Text = 'Щёлкните по двум точкам на изображении. Для отмены нажмите «Очистить».';
        else
            clearPoints();
        end
    end
    function clearPoints(varargin)
        pts = []; pickButton.Value = false;
        if ~isempty(lineHandle) && isgraphics(lineHandle), delete(lineHandle); end
        lineHandle = []; measurement.Text = 'Две точки задают один масштаб.';
    end
    function pick(~,event)
        if isempty(doc) || busy, return; end
        xy = event.IntersectionPoint(1:2);
        xy = max([1 1],min(xy,[size(doc.Pixels,2) size(doc.Pixels,1)]));
        if ~pickButton.Value
            p = round(xy);
            status.Text = sprintf('Кадр %d    ·    X = %d    Y = %d    ·    I = %.9g', ...
                doc.Index,p(1),p(2),double(doc.Pixels(p(2),p(1))));
            return
        end
        pts = [pts; xy]; %#ok<AGROW>
        if ~isempty(lineHandle) && isgraphics(lineHandle), delete(lineHandle); end
        lineHandle = line(ax,pts(:,1),pts(:,2),'Marker','o','MarkerFaceColor',cyan, ...
            'MarkerEdgeColor','k','LineWidth',1.5,'Color',cyan,'HitTest','off','PickableParts','none');
        if size(pts,1)==2
            pickButton.Value = false; updateMeasure();
            status.Text = 'Введите известное расстояние в выбранных единицах и нажмите «По точкам».';
        else
            status.Text = 'Выберите вторую точку.';
        end
    end
    function updateMeasure()
        if size(pts,1)~=2, return; end
        [v,u] = msl.Calibration.distance(doc.Calibration,pts);
        measurement.Text = sprintf('%.6g px    ·    %.7g %s',norm(diff(pts)),v,pretty(u));
    end
    function applyPoints(~,~)
        if isempty(doc) || busy, return; end
        if size(pts,1)~=2
            uialert(fig,'Сначала укажите две точки на изображении.','Масштаб'); return
        end
        try
            r = 1;
            if ratio.Value && ~strcmp(doc.Calibration.unit,'px')
                r = doc.Calibration.y/doc.Calibration.x;
            end
            c = msl.Calibration.twoPoint(pts,known.Value,units.Value,r);
            c.reference.frame = doc.Index;
            saveScale(c);
        catch e
            fail(e);
        end
    end
    function showTree(~,~)
        if isempty(reader), status.Text = 'Сначала откройте EMD.'; return; end
        stopPlay();
        win = uifigure('Name','Структура HDF5','WindowStyle','modal','Position', ...
            [max(10,fig.Position(1)+50) max(20,fig.Position(2)+30) 640 550]);
        panel = layoutGrid(win,{'1x',80,32},{'1x'},pale,10,8);
        tree = uitree(panel,'SelectionChangedFcn',@chooseNode);
        info = uitextarea(panel,'Editable','off','Value',{'Выберите группу или набор данных.'});
        openButton = button(panel,'Показать выбранное изображение',@openNode,teal,white);
        openButton.Enable = 'off';
        node = uitreenode(tree,'Text','/','NodeData','/');
        addNodes(node,reader.Tree,reader.Catalog);
        expand(node);
        whichImage = [];
        function chooseNode(~,evt)
            if isempty(evt.SelectedNodes), return; end
            path = evt.SelectedNodes(1).NodeData;
            whichImage = find(strcmp({reader.Catalog.path},path),1);
            for j=1:numel(reader.Catalog)
                if startsWith(path,[reader.Catalog(j).path '/']), whichImage = j; end
            end
            info.Value = {path,evt.SelectedNodes(1).Text};
            openButton.Enable = 'off';
            if ~isempty(whichImage)
                openButton.Enable = 'on';
                info.Value = {path,reader.Catalog(whichImage).label,reader.Catalog(whichImage).operation};
            end
        end
        function openNode(~,~)
            if isempty(whichImage), return; end
            datasets.Value = datasets.Items{whichImage};
            delete(win); selectDataset([],[]);
        end
    end
    function copyEMD(~,~)
        if busy || isempty(reader), return; end
        stopPlay();
        busy = true;
        try
            result = msl.copyDialog(fig,reader,any(cellfun(@(s) s.edited(),series)));
            if ~isempty(result)
                status.Text = ['Проверенная копия    ' result.file]; status.Tooltip = result.file;
            end
        catch e
            fail(e);
        end
        busy = false;
    end
    function exportData(~,~)
        if isempty(doc) || busy, status.Text = 'Сначала откройте EMD.'; return; end
        stopPlay(); s = series{current}; ix = doc.Index;
        if strcmp(exportScope.Value,exportScope.Items{2}), ix = 1:s.Descriptor.count; end
        if strcmp(format.Value,'png') && isa(doc.Pixels,'single')
            uialert(fig,'Для single выберите TIFF, RAW или PNG с отображаемым контрастом.','Тип данных'); return
        end
        parent = uigetdir(fileparts(reader.File),'Выберите родительскую папку для экспорта');
        if isequal(parent,0), return; end
        [~,stem] = fileparts(reader.File);
        base = sprintf('%s_set%02d_%04d-%04d_%s',stem,current,ix(1),ix(end),format.Value);
        dest = fullfile(parent,base); no = 1;
        while isfolder(dest) || isfile(dest)
            no = no+1; dest = fullfile(parent,sprintf('%s_%d',base,no));
        end
        progress = uiprogressdlg(fig,'Title','Экспорт','Message','Подготовка…','Cancelable','on');
        busy = true;
        try
            opt = struct('format',format.Value,'limits',ax.CLim,'includeMetadata',metaCheck.Value,'progress',@tick);
            writer = msl.FileExporter();
            writer.write(s,ix,dest,opt);
            close(progress); busy = false;
            status.Text = ['Сохранено   ' dest]; status.Tooltip = dest;
            uialert(fig,sprintf('Кадров сохранено — %d\n%s',numel(ix),dest),'Экспорт завершён','Icon','success');
        catch e
            busy = false; close(progress);
            if strcmp(e.identifier,'msl:Cancel'), status.Text = 'Экспорт отменён.'; else, fail(e); end
        end
        function tick(j,n)
            progress.Value = j/n; progress.Message = sprintf('Записано кадров   %d / %d',j,n);
            drawnow
            if progress.CancelRequested, error('msl:Cancel','Cancelled.'); end
        end
    end
    function fail(e)
        status.Text = e.message;
        uialert(fig,e.message,'MicroScope Lab','Interpreter','none');
    end
end

function addNodes(parent,g,cat)
for j=1:numel(g.Groups)
    child = g.Groups(j); parts = strsplit(child.Name,'/'); name = parts{end};
    i = find(strcmp({cat.path},child.Name),1);
    if ~isempty(i), name = [cat(i).label '   ·   ' name]; end
    sub = uitreenode(parent,'Text',name,'NodeData',child.Name);
    addNodes(sub,child,cat);
end
for j=1:numel(g.Datasets)
    d = g.Datasets(j); path = [g.Name '/' d.Name]; path = strrep(path,'//','/');
    dims = strjoin(cellstr(string(fliplr(d.Dataspace.Size(:).'))),' × ');
    s = sprintf('%s    [%s]   %s',d.Name,dims,d.Datatype.Class);
    uitreenode(parent,'Text',s,'NodeData',path);
end
end

function g = layoutGrid(parent,rows,cols,color,pad,gap)
g = uigridlayout(parent,[numel(rows) numel(cols)],'RowHeight',rows,'ColumnWidth',cols, ...
    'BackgroundColor',color,'ColumnSpacing',gap,'RowSpacing',gap,'Padding',pad*[1 1 1 1]);
end
function v = label(parent,caption,sz,color,weight)
v = uilabel(parent,'Text',caption,'FontSize',sz,'FontColor',color,'FontWeight',weight,'Interpreter','none');
end
function v = button(parent,caption,callback,bg,fg)
v = uibutton(parent,'push','Text',caption,'ButtonPushedFcn',callback,'BackgroundColor',bg, ...
    'FontColor',fg,'FontWeight','bold','FontSize',12);
end
function s = pretty(unit)
s = strrep(strrep(unit,'A','Å'),'um','µm');
end
function s = scaleText(c)
if strcmp(c.unit,'px'), s = 'Нет достоверной калибровки'; return; end
s = sprintf('%.9g × %.9g %s/px',c.x,c.y,pretty(c.unit));
end
