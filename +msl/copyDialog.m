function result = copyDialog(parent,reader,hasEdits)
% A selection is just a preview. Until Save is pressed nothing is written.
result = [];
c = reader.Catalog;
options = {'Все слои  ·  точная копия файла'};
modes = {'all'}; plans = {msl.emdPlan(reader,'all')};
notice = 'Копия сохраняет исходную калибровку и метаданные эксперимента.';
if hasEdits
    notice = 'Ручная калибровка останется в сеансе. Для её переноса используйте экспорт с JSON.';
end
try
    msl.emdPlan(reader,'inspect');
    if any(strcmp({c.operation},'ImageFilteringOperation'))
        plans{end+1} = msl.emdPlan(reader,'no-wiener');
        modes{end+1} = 'no-wiener'; options{end+1} = 'Без Radial Wiener';
    end
    if any(strcmp({c.operation},'IntegrationOperation'))
        plans{end+1} = msl.emdPlan(reader,'raw-only');
        modes{end+1} = 'raw-only'; options{end+1} = 'Только исходная серия STEM';
    end
    if numel(c)==1, notice = ['Производных слоёв нет. ' notice]; end
catch e
    notice = ['Выборочная запись недоступна. ' e.message '  ' notice];
end
ink = [.08 .17 .23]; teal = [0 .4 .41]; pale = [.94 .96 .97];
win = uifigure('Name','MicroScope Lab   /   Копия EMD','WindowStyle','modal', ...
    'Visible','off','Resize','off','Tag','copyDialog','Position',[100 100 680 504]);
finish = onCleanup(@() closeWindow(win)); %#ok<NASGU>
win.Position(1:2) = max([10 35],parent.Position(1:2)+(parent.Position(3:4)-win.Position(3:4))/2);
g = uigridlayout(win,[8 1],'RowHeight',{27,22,34,146,56,54,26,36}, ...
    'RowSpacing',8,'Padding',[18 16 18 16],'BackgroundColor',[1 1 1]);
uilabel(g,'Text','Какие слои сохранить в новом файле?','FontSize',19,'FontColor',ink,'FontWeight','bold');
[folder,stem,ext] = fileparts(reader.File);
uilabel(g,'Text',[stem ext '    ·    оригинал открыт только для чтения'],'FontColor',teal,'Interpreter','none');
choice = uidropdown(g,'Items',options,'ItemsData',modes,'Value','all','Tag','copyMode', ...
    'ValueChangedFcn',@refresh);
table = uitable(g,'ColumnName',{'Набор изображений','Кадры','В копии'}, ...
    'ColumnWidth',{330 75 200},'RowName',{},'ColumnEditable',false(1,3));
info = uilabel(g,'WordWrap','on','FontSize',13,'FontColor',ink,'Interpreter','none');
uilabel(g,'Text',notice,'WordWrap','on','FontColor',[.38 .34 .23],'FontSize',12, ...
    'Interpreter','none','Tooltip',notice);
uilabel(g,'Text','Проверка перед сохранением обязательна. Перезапись файлов отключена.', ...
    'FontWeight','bold','FontSize',12,'FontColor',teal);
buttons = uigridlayout(g,[1 3],'ColumnWidth',{134,'1x',195},'Padding',[0 0 0 0],'BackgroundColor',[1 1 1]);
uibutton(buttons,'Text','Вернуть все слои','ButtonPushedFcn',@reset,'BackgroundColor',pale);
uibutton(buttons,'Text','Отмена','ButtonPushedFcn',@(~,~) delete(win));
uibutton(buttons,'Text','Сохранить копию…','ButtonPushedFcn',@save,'Tag','confirmCopy', ...
    'BackgroundColor',teal,'FontColor',[1 1 1],'FontWeight','bold');
refresh(); win.Visible = 'on'; uiwait(win);
    function refresh(varargin)
        plan = plans{strcmp(modes,choice.Value)};
        rows = cell(numel(c),3);
        for i=1:numel(c)
            state = 'Сохранить';
            if ismember(i,plan.remove), state = 'Исключить'; end
            if strcmp(c(i).operation,'StemInputOperation'), state = 'Сохранить · защищён'; end
            rows(i,:) = {c(i).label,c(i).count,state};
        end
        table.Data = rows;
        if isempty(plan.remove)
            info.Text = 'Все данные и настройки будут скопированы побайтово, без изменений.';
        else
            info.Text = sprintf(['Исключаемых наборов — %d. Связанных аннотаций — %d. ' ...
                'Миниатюра будет обновлена. Совместимость изменённой копии с Velox требует проверки.'], ...
                numel(plan.remove),plan.annotations);
        end
    end
    function reset(~,~)
        choice.Value = 'all'; refresh();
    end
    function save(~,~)
        mode = choice.Value;
        suffixes = struct('all','copy','no_wiener','no-wiener','raw_only','raw-only');
        name = [stem '_' suffixes.(strrep(mode,'-','_')) '.emd'];
        [new,where] = uiputfile({'*.emd','Velox EMD (*.emd)'},'Новое имя копии EMD',fullfile(folder,name));
        if isequal(new,0), return; end
        [~,~,endPart] = fileparts(new);
        if isempty(endPart), new = [new '.emd']; end
        target = fullfile(where,new);
        if isfile(target) || isfolder(target)
            uialert(win,'Выберите новое имя. Существующий файл останется без изменений.','Имя занято'); return
        end
        dlg = uiprogressdlg(win,'Title','Копия EMD','Message','Проверка…','Cancelable','on');
        try
            output = msl.saveEMD(reader,target,mode,@tick);
        catch e
            close(dlg);
            if strcmp(e.identifier,'msl:Cancel')
                info.Text = 'Сохранение отменено. Оригинал не изменён.';
            else
                uialert(win,e.message,'Копия не сохранена','Interpreter','none');
            end
            return
        end
        close(dlg); result = output; delete(win);
        uialert(parent,sprintf('Проверено кадров — %d. Размер копии — %.2f МиБ.\n%s\n\nОткрытым остался оригинал.', ...
            output.framesVerified,output.bytes/2^20,target),'Копия EMD сохранена','Icon','success','Interpreter','none');
        function tick(fraction,message)
            dlg.Value = fraction; dlg.Message = message; drawnow
            if dlg.CancelRequested, error('msl:Cancel','Cancelled.'); end
        end
    end
end
function closeWindow(win)
if isvalid(win), delete(win); end
end
