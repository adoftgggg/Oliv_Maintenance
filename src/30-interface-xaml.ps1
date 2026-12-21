[xml]$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance" Width="1340" Height="860" MinWidth="640" MinHeight="480"
        WindowStartupLocation="CenterScreen" WindowStyle="SingleBorderWindow" ResizeMode="CanResize"
        Background="{DynamicResource SideBrush}" Foreground="{DynamicResource FgBrush}"
        FontFamily="Segoe UI" FontSize="13">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="48" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <!-- Couleurs : valeurs du thème sombre au chargement, remplacées par Set-Theme ($Themes, 32-interface-base.ps1).
         Surfaces : BgBrush (fond des pages) < SideBrush (barre latérale, barre de titre) < PanelBrush (cartes)
         < ElevBrush (menus, listes déroulantes, info-bulles). LineBrush : contours discrets (cartes, filets) ;
         StrokeBrush : contours des commandes (boutons, champs). Couleurs d'état : texte (OkFg...) et fond teinté (OkBg...). -->
    <SolidColorBrush x:Key="BgBrush" Color="#16171B"/>
    <SolidColorBrush x:Key="SideBrush" Color="#1B1C21"/>
    <SolidColorBrush x:Key="PanelBrush" Color="#202127"/>
    <SolidColorBrush x:Key="ElevBrush" Color="#292A31"/>
    <SolidColorBrush x:Key="InputBrush" Color="#18191D"/>
    <SolidColorBrush x:Key="LineBrush" Color="#2E3038"/>
    <SolidColorBrush x:Key="StrokeBrush" Color="#3D4049"/>
    <SolidColorBrush x:Key="FgBrush" Color="#ECEDF1"/>
    <SolidColorBrush x:Key="MutedBrush" Color="#A2A6B0"/>
    <SolidColorBrush x:Key="AccentBrush" Color="#3D7BFA"/>
    <SolidColorBrush x:Key="AccentHoverBrush" Color="#5A8FFB"/>
    <SolidColorBrush x:Key="AccentPressBrush" Color="#2F6AE6"/>
    <SolidColorBrush x:Key="AccentSoftBrush" Color="#2B3D7BFA"/>
    <SolidColorBrush x:Key="HeadBrush" Color="#8AB4FF"/>
    <SolidColorBrush x:Key="BtnBrush" Color="#2A2C33"/>
    <SolidColorBrush x:Key="BtnHoverBrush" Color="#33363E"/>
    <SolidColorBrush x:Key="BtnPressBrush" Color="#25272D"/>
    <SolidColorBrush x:Key="OnAccentBrush" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="HoverBrush" Color="#26282F"/>
    <SolidColorBrush x:Key="NavSelBrush" Color="#2A2C34"/>
    <SolidColorBrush x:Key="ScrollBrush" Color="#4A4D57"/>
    <SolidColorBrush x:Key="CheckBorderBrush" Color="#80848F"/>
    <SolidColorBrush x:Key="SelBrush" Color="#3D7BFA"/>
    <SolidColorBrush x:Key="OkFgBrush" Color="#4CD787"/>
    <SolidColorBrush x:Key="WarnFgBrush" Color="#F5B83D"/>
    <SolidColorBrush x:Key="ErrFgBrush" Color="#FF7B7B"/>
    <SolidColorBrush x:Key="OkBgBrush" Color="#224CD787"/>
    <SolidColorBrush x:Key="WarnBgBrush" Color="#22F5B83D"/>
    <SolidColorBrush x:Key="ErrBgBrush" Color="#22FF7B7B"/>
    <SolidColorBrush x:Key="PendBgBrush" Color="#2E2717"/>
    <SolidColorBrush x:Key="ToggleOffBrush" Color="#8A8E98"/>
    <SolidColorBrush x:Key="DisabledFgBrush" Color="#6F737D"/>
    <SolidColorBrush x:Key="MemChartBrush" Color="#A78BFA"/>
    <SolidColorBrush x:Key="DiskChartBrush" Color="#2DD4BF"/>

    <!-- contour de focus au clavier (Tab) : anneau bleu autour de la commande, jamais à la souris -->
    <Style x:Key="FocusRing">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate>
            <Rectangle Margin="-3" RadiusX="8" RadiusY="8" Stroke="{DynamicResource AccentBrush}" StrokeThickness="2" SnapsToDevicePixels="True"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="HoverPlain" TargetType="Border">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="CornerRadius" Value="6"/>
      <Setter Property="Margin" Value="0,1"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource HoverBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="HoverLine" TargetType="Border">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource HoverBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <!-- ligne de la liste des services : comme HoverPlain, mais hors de l'index de la recherche globale -->
    <Style x:Key="SvcRow" TargetType="Border">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="CornerRadius" Value="6"/>
      <Setter Property="Margin" Value="0,1"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource HoverBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="HoverRow" TargetType="Border">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="CornerRadius" Value="6"/>
      <Setter Property="Margin" Value="0,1"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource HoverBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <!-- Boutons : un seul gabarit pour tous (coins de 6 px, contour discret, survol, appui, grisé à 40 %). Tag="on" : choix
         en cours d'un groupe (filtres, rubriques) : fond bleu teinté, texte bleu -->
    <Style x:Key="NavBtn" TargetType="Button">
      <!-- info-bulle aussi sur un bouton grisé : elle donne la raison -->
      <Setter Property="ToolTipService.ShowOnDisabled" Value="True"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Background" Value="{DynamicResource BtnBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Width" Value="132"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Margin" Value="0,0,6,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center" RecognizesAccessKey="False"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BtnHoverBrush}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BtnPressBrush}"/>
              </Trigger>
              <MultiTrigger>
                <MultiTrigger.Conditions>
                  <Condition Property="IsMouseOver" Value="True"/>
                  <Condition Property="Tag" Value="on"/>
                </MultiTrigger.Conditions>
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentSoftBrush}"/>
              </MultiTrigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.42"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Tag" Value="on">
          <Setter Property="Background" Value="{DynamicResource AccentSoftBrush}"/>
          <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
          <Setter Property="Foreground" Value="{DynamicResource HeadBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <Style x:Key="ActionBtn" TargetType="Button" BasedOn="{StaticResource NavBtn}">
      <Setter Property="Width" Value="Auto"/>
      <Setter Property="MinWidth" Value="88"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="Normal"/>
      <Setter Property="Padding" Value="14,0"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
    </Style>

    <!-- 2.0 : sélecteur segmenté (un seul choix parmi plusieurs, même forme que Simple / Expert) : boutons dans un cadre
         arrondi, choix actif (Tag = on) en couleur d'accent -->
    <Style x:Key="SegBox" TargetType="Border">
      <Setter Property="Height" Value="32"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="Padding" Value="2"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Background" Value="{DynamicResource BgBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource LineBrush}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="SegBtn" TargetType="Button" BasedOn="{StaticResource ActionBtn}">
      <Setter Property="Height" Value="26"/>
      <Setter Property="MinWidth" Value="0"/>
      <Setter Property="Padding" Value="14,0"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="13" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="False"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
              </Trigger>
              <Trigger Property="Tag" Value="on">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
              <!-- désactivé (pendant une lecture) : estompé, choix actif toujours lisible -->
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Bd" Property="Opacity" Value="0.55"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>      <!-- texte du choix actif : déclencheur de style (celui hérité des boutons, texte en couleur d'accent, l'emporte sur le modèle) -->
      <Style.Triggers>
        <Trigger Property="Tag" Value="on">
          <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
          <Setter Property="FontWeight" Value="SemiBold"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button" BasedOn="{StaticResource ActionBtn}">
      <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center" RecognizesAccessKey="False"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentHoverBrush}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentHoverBrush}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentPressBrush}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentPressBrush}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <!-- bouton bleu grisé : gris neutre (un bleu pâle passait pour actif) -->
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BtnBrush}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource DisabledFgBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Tag" Value="on">
          <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
          <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <!-- bouton-icône (glyphe Segoe Fluent Icons) : sans fond ni contour au repos ; nom lu par le Narrateur = son infobulle -->
    <Style x:Key="IconBtn" TargetType="Button" BasedOn="{StaticResource NavBtn}">
      <Setter Property="AutomationProperties.Name" Value="{Binding ToolTip, RelativeSource={RelativeSource Self}}"/>
      <Setter Property="Width" Value="36"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="Normal"/>
      <Setter Property="Margin" Value="2,0"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
    </Style>

    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="CardIcon" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="Foreground" Value="{DynamicResource HeadBrush}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Margin" Value="0,0,10,0"/>
    </Style>

    <!-- entrée de la barre latérale : icône + libellé (+ pastille), fond discret au survol et sur la page en cours ; repère
         bleu animé à gauche (TabIndicator, Move-TabIndicator) -->
    <Style x:Key="TabBtn" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource MutedBrush}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Padding" Value="14,0"/>
      <Setter Property="Margin" Value="0,0,0,2"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center" RecognizesAccessKey="False"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
              </Trigger>
              <Trigger Property="Tag" Value="on">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource NavSelBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- boutons de la barre de titre (réduire, agrandir) et fermer : pleine hauteur, comme ceux de Windows -->
    <Style x:Key="CaptionBtn" TargetType="Button" BasedOn="{StaticResource IconBtn}">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Margin" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BtnHoverBrush}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BtnPressBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CloseBtn" TargetType="Button" BasedOn="{StaticResource IconBtn}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="6">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#C42B1C"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#A32518"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CaptionCloseBtn" TargetType="Button" BasedOn="{StaticResource CaptionBtn}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#C42B1C"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#A32518"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- action risquée (suppression, réinitialisation) : texte rouge sur fond rouge teinté -->
    <Style x:Key="WarnBtn" TargetType="Button" BasedOn="{StaticResource ActionBtn}">
      <Setter Property="Foreground" Value="{DynamicResource ErrFgBrush}"/>
      <Setter Property="Background" Value="{DynamicResource ErrBgBrush}"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>

    <Style x:Key="Muted" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource MutedBrush}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style x:Key="TaskCheck" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Margin" Value="0,3"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
      <Setter Property="ToolTipService.ShowDuration" Value="30000"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" BorderThickness="1.5"
                      BorderBrush="{DynamicResource CheckBorderBrush}" Background="Transparent"
                      VerticalAlignment="{TemplateBinding VerticalContentAlignment}">
                <TextBlock x:Name="Mark" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="11" Foreground="{DynamicResource OnAccentBrush}"
                           HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <ContentPresenter Margin="9,0,0,0" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource HoverBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Mark" Property="Text" Value="&#xE73E;"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="{x:Null}">
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Mark" Property="Text" Value="&#xE738;"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="TaskRadio" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Margin" Value="0,3"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="Box" Width="18" Height="18" CornerRadius="9" BorderThickness="1.5"
                      BorderBrush="{DynamicResource CheckBorderBrush}" Background="Transparent"
                      VerticalAlignment="{TemplateBinding VerticalContentAlignment}">
                <Ellipse x:Name="Dot" Width="8" Height="8" Fill="{DynamicResource OnAccentBrush}" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Margin="9,0,0,0" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- interrupteur façon Windows 11 : éteint = contour et curseur gris, allumé = piste bleue et curseur blanc -->
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="ToolTipService.ShowDuration" Value="30000"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="Track" Width="40" Height="20" CornerRadius="10" BorderThickness="1.5" BorderBrush="{DynamicResource ToggleOffBrush}" Background="Transparent" VerticalAlignment="Center">
                <Ellipse x:Name="Knob" Width="10" Height="10" Fill="{DynamicResource ToggleOffBrush}" HorizontalAlignment="Left" Margin="4,0,0,0"/>
              </Border>
              <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource HoverBrush}"/>
                <Setter TargetName="Knob" Property="Width" Value="12"/>
                <Setter TargetName="Knob" Property="Height" Value="12"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Track" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Knob" Property="Fill" Value="{DynamicResource OnAccentBrush}"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,4,0"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- carte : surface légèrement plus claire que le fond, contour discret, coins de 10 px -->
    <Style x:Key="Panel" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource PanelBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource LineBrush}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="10"/>
    </Style>

    <!-- champs de saisie : fond creusé, contour discret, contour bleu au focus (même aspect partout) -->
    <Style TargetType="TextBox">
      <Setter Property="SelectionBrush" Value="{DynamicResource SelBrush}"/>
      <Setter Property="SelectionOpacity" Value="0.45"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Background" Value="{DynamicResource InputBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="6,3"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" SnapsToDevicePixels="True">
              <ScrollViewer x:Name="PART_ContentHost" Focusable="False" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
                            HorizontalScrollBarVisibility="{TemplateBinding HorizontalScrollBarVisibility}" VerticalScrollBarVisibility="{TemplateBinding VerticalScrollBarVisibility}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource CheckBorderBrush}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <!-- zone de texte à défilement (Terminal, hosts, PATH, listes) : texte en haut et défilement réel (centré, la zone
           prenait la hauteur du texte, le contenu flottait au milieu et la barre de défilement ne servait à rien) -->
      <Style.Triggers>
        <Trigger Property="VerticalScrollBarVisibility" Value="Auto"><Setter Property="VerticalContentAlignment" Value="Stretch"/></Trigger>
        <Trigger Property="VerticalScrollBarVisibility" Value="Visible"><Setter Property="VerticalContentAlignment" Value="Stretch"/></Trigger>
        <Trigger Property="AcceptsReturn" Value="True"><Setter Property="VerticalContentAlignment" Value="Stretch"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="PasswordBox">
      <Setter Property="SelectionBrush" Value="{DynamicResource SelBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Background" Value="{DynamicResource InputBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="6,3"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" SnapsToDevicePixels="True">
              <ScrollViewer x:Name="PART_ContentHost" Focusable="False" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource CheckBorderBrush}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- barres de progression : piste fine arrondie ; indéterminée : reflet bleu qui défile -->
    <Style TargetType="ProgressBar">
      <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="Background" Value="{DynamicResource LineBrush}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Height" Value="4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid ClipToBounds="True" SnapsToDevicePixels="True">
              <Border x:Name="PART_Track" CornerRadius="3" Background="{TemplateBinding Background}"/>
              <Border x:Name="PART_Indicator" CornerRadius="3" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left"/>
              <Border x:Name="Run" CornerRadius="3" Visibility="Collapsed">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                    <LinearGradientBrush.RelativeTransform><TranslateTransform X="-1"/></LinearGradientBrush.RelativeTransform>
                    <GradientStop Color="Transparent" Offset="0.2"/>
                    <GradientStop Color="{Binding Foreground.Color, RelativeSource={RelativeSource TemplatedParent}}" Offset="0.5"/>
                    <GradientStop Color="Transparent" Offset="0.8"/>
                  </LinearGradientBrush>
                </Border.Background>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsIndeterminate" Value="True">
                <Setter TargetName="PART_Indicator" Property="Visibility" Value="Collapsed"/>
                <Setter TargetName="Run" Property="Visibility" Value="Visible"/>
                <Trigger.EnterActions>
                  <BeginStoryboard x:Name="RunAnim">
                    <Storyboard RepeatBehavior="Forever">
                      <DoubleAnimation Storyboard.TargetName="Run" Storyboard.TargetProperty="(Border.Background).(Brush.RelativeTransform).(TranslateTransform.X)" From="-1" To="1" Duration="0:0:1.4"/>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions><StopStoryboard BeginStoryboardName="RunAnim"/></Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="{DynamicResource ElevBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
      <Setter Property="Padding" Value="10,6"/>
      <Setter Property="MaxWidth" Value="560"/>
      <Setter Property="HasDropShadow" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Setter Property="ContentTemplate">
        <Setter.Value>
          <DataTemplate>
            <TextBlock Text="{Binding}" TextWrapping="Wrap"/>
          </DataTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Listes déroulantes (ComboBox) : même aspect que les menus de l'application (Show-ChoiceMenu) : bouton arrondi avec
         flèche, liste flottante arrondie avec ombre, coche bleue sur le choix en cours, lignes arrondies au survol -->
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="5" Padding="8,6,14,6">
              <DockPanel>
                <TextBlock x:Name="Chk" DockPanel.Dock="Left" Width="22" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center" Foreground="{DynamicResource AccentBrush}"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </DockPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="Chk" Property="Text" Value="&#xE73E;"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="SnapsToDevicePixels" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton x:Name="Tg" Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="B" CornerRadius="6" BorderThickness="1" Background="{DynamicResource BtnBrush}" BorderBrush="{DynamicResource StrokeBrush}">
                      <TextBlock Text="&#xE70D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,11,0" Foreground="{DynamicResource MutedBrush}"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource BtnHoverBrush}"/></Trigger>
                      <Trigger Property="IsChecked" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/></Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter IsHitTestVisible="False" Margin="12,0,30,0" VerticalAlignment="Center" HorizontalAlignment="Left"
                                Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" VerticalOffset="4" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade"
                     IsOpen="{TemplateBinding IsDropDownOpen}">
                <Border Margin="0,0,12,12" LayoutTransform="{DynamicResource UiMenuZoom}" MinWidth="{TemplateBinding ActualWidth}" Padding="4" CornerRadius="8" BorderThickness="1"
                        Background="{DynamicResource ElevBrush}" BorderBrush="{DynamicResource StrokeBrush}" TextElement.FontFamily="Segoe UI" TextElement.FontSize="13">
                  <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.28"/></Border.Effect>
                  <ScrollViewer MaxHeight="384" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Menus déroulants (clic sur un bouton « ... » ou clic droit) : même aspect que la liste de choix des réglages
         (Show-ChoiceMenu) : cadre arrondi avec ombre, lignes arrondies au survol, coche à gauche, sous-menus identiques.
         Ombre dessinée par le modèle : HasDropShadow laissé à vrai pour garder la fenêtre flottante transparente (coins) -->
    <Style TargetType="ContextMenu">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="HasDropShadow" Value="True"/>
      <Setter Property="SnapsToDevicePixels" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ContextMenu">
            <Border Margin="0,0,12,12" LayoutTransform="{DynamicResource UiMenuZoom}" MinWidth="180" Padding="4" CornerRadius="8" BorderThickness="1"
                    Background="{DynamicResource ElevBrush}" BorderBrush="{DynamicResource StrokeBrush}">
              <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.28"/></Border.Effect>
              <ScrollViewer MaxHeight="560" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle"/>
              </ScrollViewer>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="MenuItem">
            <Grid>
              <Border x:Name="Bd" Background="Transparent" CornerRadius="5" Padding="8,7,14,7">
                <DockPanel>
                  <TextBlock x:Name="Chk" DockPanel.Dock="Left" Width="22" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center" Foreground="{DynamicResource AccentBrush}"/>
                  <TextBlock x:Name="Gest" DockPanel.Dock="Right" Margin="24,0,0,0" VerticalAlignment="Center" FontSize="12"
                             Foreground="{DynamicResource MutedBrush}" Text="{TemplateBinding InputGestureText}"/>
                  <TextBlock x:Name="Arrow" DockPanel.Dock="Right" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Margin="14,0,0,0"
                             VerticalAlignment="Center" Text="&#xE76C;" Visibility="Collapsed"/>
                  <ContentPresenter ContentSource="Header" RecognizesAccessKey="False" VerticalAlignment="Center"/>
                </DockPanel>
              </Border>
              <Popup x:Name="PART_Popup" Placement="Right" HorizontalOffset="-4" VerticalOffset="-5" AllowsTransparency="True" Focusable="False"
                     PopupAnimation="Fade" IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}">
                <Border Margin="0,0,12,12" LayoutTransform="{DynamicResource UiMenuZoom}" MinWidth="180" Padding="4" CornerRadius="8" BorderThickness="1"
                        Background="{DynamicResource ElevBrush}" BorderBrush="{DynamicResource StrokeBrush}"
                        TextElement.FontFamily="Segoe UI" TextElement.FontSize="13">
                  <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.28"/></Border.Effect>
                  <ScrollViewer MaxHeight="560" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Chk" Property="Text" Value="&#xE73E;"/>
              </Trigger>
              <Trigger Property="Role" Value="SubmenuHeader">
                <Setter TargetName="Arrow" Property="Visibility" Value="Visible"/>
              </Trigger>
              <!-- sans raccourci clavier : pas d'espace vide réservé à droite (avant : 24 px de plus sur tous les menus) -->
              <Trigger Property="InputGestureText" Value="">
                <Setter TargetName="Gest" Property="Visibility" Value="Collapsed"/>
              </Trigger>
              <Trigger Property="InputGestureText" Value="{x:Null}">
                <Setter TargetName="Gest" Property="Visibility" Value="Collapsed"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="{DynamicResource DisabledFgBrush}"/>
                <Setter Property="Cursor" Value="Arrow"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="{x:Static MenuItem.SeparatorStyleKey}" TargetType="Separator">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Separator">
            <Border Height="1" Margin="8,4" Background="{DynamicResource LineBrush}"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- barres de défilement fines : curseur arrondi discret, plus visible au survol -->
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="{TemplateBinding Background}">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/>
                </Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border x:Name="T" CornerRadius="3" Margin="3,2" Background="{DynamicResource ScrollBrush}"/>
                        <ControlTemplate.Triggers>
                          <Trigger Property="IsMouseOver" Value="True">
                            <Setter TargetName="T" Property="Background" Value="{DynamicResource MutedBrush}"/>
                            <Setter TargetName="T" Property="Margin" Value="2,2"/>
                          </Trigger>
                        </ControlTemplate.Triggers>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="10"/>
          <Setter Property="MinHeight" Value="10"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Grid Background="{TemplateBinding Background}">
                  <Track x:Name="PART_Track" IsDirectionReversed="False">
                    <Track.DecreaseRepeatButton>
                      <RepeatButton Command="ScrollBar.PageLeftCommand" Opacity="0" Focusable="False"/>
                    </Track.DecreaseRepeatButton>
                    <Track.IncreaseRepeatButton>
                      <RepeatButton Command="ScrollBar.PageRightCommand" Opacity="0" Focusable="False"/>
                    </Track.IncreaseRepeatButton>
                    <Track.Thumb>
                      <Thumb>
                        <Thumb.Template>
                          <ControlTemplate TargetType="Thumb">
                            <Border x:Name="T" CornerRadius="3" Margin="2,3" Background="{DynamicResource ScrollBrush}"/>
                            <ControlTemplate.Triggers>
                              <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="T" Property="Background" Value="{DynamicResource MutedBrush}"/>
                                <Setter TargetName="T" Property="Margin" Value="2,2"/>
                              </Trigger>
                            </ControlTemplate.Triggers>
                          </ControlTemplate>
                        </Thumb.Template>
                      </Thumb>
                    </Track.Thumb>
                  </Track>
                </Grid>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Border x:Name="RootBorder" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- barre de titre : menu, nom de l'application, recherche globale, mode, Journal, Paramètres, boutons de la fenêtre -->
      <Grid x:Name="HeaderBar" Grid.Row="0" Grid.ColumnSpan="2" Background="{DynamicResource SideBrush}" Height="48">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="10,0,0,0">
          <Button x:Name="NavToggle" Content="&#xE700;" Style="{StaticResource IconBtn}" ToolTip="Replier ou déplier le menu" Margin="0,0,8,0"/>
          <Image x:Name="HeadLogo" Width="20" Height="20" Margin="0,0,10,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality" Visibility="Collapsed"/>
          <TextBlock x:Name="HeadTitle" Text="Oliv_Maintenance" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center" Foreground="{DynamicResource MutedBrush}"/>
          <!-- 2.0 : version installée visible en permanence, à côté du nom (avant : seulement dans Paramètres) -->
          <Border x:Name="HeadVersion" CornerRadius="9" Padding="8,1,8,2" Margin="8,0,0,0" VerticalAlignment="Center" Background="{DynamicResource AccentSoftBrush}">
            <TextBlock x:Name="HeadVersionText" FontSize="11.5" FontWeight="SemiBold" Foreground="{DynamicResource AccentBrush}"/>
          </Border>
        </StackPanel>
        <!-- recherche globale : champ arrondi centré dans l'en-tête, cliquable malgré la zone de titre (WindowChrome) -->
        <Border x:Name="SearchBox" Grid.Column="1" HorizontalAlignment="Center" VerticalAlignment="Center" Width="360" Height="36" Margin="12,0,12,0"
                CornerRadius="18" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" WindowChrome.IsHitTestVisibleInChrome="True" Cursor="IBeam">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" Foreground="{DynamicResource AccentBrush}" Margin="14,0,8,0" VerticalAlignment="Center"/>
            <!-- gabarit minimal : aucun fond ni cadre système au focus, seul le texte et le curseur s'affichent -->
            <TextBox x:Name="GlobalSearch" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" VerticalContentAlignment="Center" Padding="0" FontSize="13">
              <TextBox.Template>
                <ControlTemplate TargetType="TextBox">
                  <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/>
                </ControlTemplate>
              </TextBox.Template>
            </TextBox>
            <TextBlock x:Name="SearchHint" Grid.Column="1" Text="Rechercher dans l&apos;application" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False" TextTrimming="CharacterEllipsis"/>
            <Border x:Name="SearchKey" Grid.Column="2" Margin="8,0,12,0" Padding="6,1,6,1" CornerRadius="4" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center" IsHitTestVisible="False">
              <TextBlock Text="Ctrl+F" FontSize="11" Foreground="{DynamicResource MutedBrush}"/>
            </Border>
            <Popup x:Name="SearchPop" PopupAnimation="Fade" PlacementTarget="{Binding ElementName=SearchBox}" Placement="Bottom" StaysOpen="False" AllowsTransparency="True" VerticalOffset="6" HorizontalOffset="-60">
              <Border Width="480" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="10" Margin="0,0,14,14">
                <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.28"/></Border.Effect>
                <DockPanel>
                  <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,1,0,0" Padding="14,7,14,8">
                    <TextBlock FontSize="11" Foreground="{DynamicResource MutedBrush}" Text="&#x2191;&#x2193; pour choisir  &#xB7;  Entrée pour ouvrir  &#xB7;  Échap pour fermer"/>
                  </Border>
                  <ScrollViewer MaxHeight="520" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="SearchList" Margin="6"/></ScrollViewer>
                </DockPanel>
              </Border>
            </Popup>
          </Grid>
        </Border>
        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Stretch">
          <!-- mode Simple (vue d'ensemble et Journal) / Expert (tous les onglets) : 70b-vue-ensemble.ps1 -->
          <Border x:Name="ModeSwitch" Height="30" CornerRadius="15" BorderThickness="1" BorderBrush="{DynamicResource StrokeBrush}" Background="{DynamicResource BgBrush}" Padding="2" Margin="0,0,8,0" VerticalAlignment="Center" WindowChrome.IsHitTestVisibleInChrome="True" Cursor="Hand">
            <StackPanel Orientation="Horizontal">
              <Border x:Name="ModeSimple" CornerRadius="13" Padding="14,0" ToolTip="Mode Simple : vue d&apos;ensemble du poste et actions essentielles (mises à jour, nettoyage, optimisation)">
                <TextBlock x:Name="ModeSimpleText" Text="Simple" FontSize="12" VerticalAlignment="Center"/>
              </Border>
              <Border x:Name="ModeExpert" CornerRadius="13" Padding="14,0" ToolTip="Mode Expert : tous les onglets et tous les réglages">
                <TextBlock x:Name="ModeExpertText" Text="Expert" FontSize="12" VerticalAlignment="Center"/>
              </Border>
            </StackPanel>
          </Border>
          <Button x:Name="LogIconBtn" VerticalAlignment="Center" Content="&#xE81C;" Style="{StaticResource IconBtn}" ToolTip="Journal : actions de la session et historique du poste"/>
          <Button x:Name="SearchIconBtn" VerticalAlignment="Center" Content="&#xE721;" Style="{StaticResource IconBtn}" ToolTip="Rechercher dans l&apos;application (Ctrl+F)" Visibility="Collapsed"/>
          <Button x:Name="ThemeBtn" VerticalAlignment="Center" Content="&#xE713;" Style="{StaticResource IconBtn}" ToolTip="Paramètres"/>
          <Button x:Name="MinBtn" Content="&#xE921;" Style="{StaticResource CaptionBtn}" Margin="8,0,0,0" ToolTip="Réduire"/>
          <Button x:Name="MaxBtn" Content="&#xE922;" Style="{StaticResource CaptionBtn}" ToolTip="Agrandir"/>
          <Button x:Name="CloseBtn" Content="&#xE8BB;" Style="{StaticResource CaptionCloseBtn}" ToolTip="Fermer"/>
        </StackPanel>
      </Grid>

      <!-- barre latérale : pages de l'application (Ctrl+1 à Ctrl+9), repère bleu animé sur la page en cours, poste en bas ;
           repliée en icônes seules quand la fenêtre est étroite ou à la demande (Set-TabFormat, 84-mise-en-page.ps1) -->
      <Border x:Name="SideBar" Grid.Row="1" Grid.RowSpan="5" Grid.Column="0" Width="212" Background="{DynamicResource SideBrush}">
        <DockPanel Margin="10,4,10,12">
          <TextBlock x:Name="AppInfo" DockPanel.Dock="Bottom" Foreground="{DynamicResource MutedBrush}" FontSize="11" TextWrapping="Wrap" Margin="10,10,4,0" LineHeight="16"/>
          <ScrollViewer x:Name="SideScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <Grid>
              <StackPanel x:Name="TabStrip" Orientation="Vertical">
                  <Button x:Name="NavInfo" Style="{StaticResource TabBtn}" Tag="on">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE80F;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Accueil" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavMaint" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE90F;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Maintenance" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavPerf" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE770;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Système" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavSecu" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE72E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Sécurité" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavPerso" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE771;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Personnalisation" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavHw" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE772;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Périphériques" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavApps" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE71D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Applications" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavSvc" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE912;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Services et tâches" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavNet" Style="{StaticResource TabBtn}">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE968;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Réseau" VerticalAlignment="Center"/></StackPanel>
                  </Button>
                  <Button x:Name="NavLog" Style="{StaticResource TabBtn}" Visibility="Collapsed">
                    <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE81C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock TextWrapping="Wrap" Text="Journal" VerticalAlignment="Center"/></StackPanel>
                  </Button>
              </StackPanel>
              <Canvas x:Name="TabCanvas" IsHitTestVisible="False" Panel.ZIndex="1">
                <Border x:Name="TabIndicator" Width="3" Height="18" CornerRadius="1.5" Background="{DynamicResource AccentBrush}" Visibility="Hidden"/>
              </Canvas>
            </Grid>
          </ScrollViewer>
        </DockPanel>
      </Border>
      <!-- zone de contenu : surface du fond, coin supérieur gauche arrondi contre la barre latérale -->
      <Border Grid.Row="1" Grid.RowSpan="5" Grid.Column="1" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1,1,0,0" CornerRadius="10,0,0,0"/>

      <!-- 2.0 b13 : bandeaux du haut refaits sur un seul modèle (comme les lignes de 95-activites : New-NoticeRow) :
           carte teintée arrondie, pastille d'icône, titre + détail, actions à droite, croix pour masquer -->
      <Border x:Name="PendingBar" Grid.Row="2" Grid.Column="1" Background="{DynamicResource WarnBgBrush}" CornerRadius="10" Padding="12,10,10,10" Margin="20,12,20,0" Visibility="Collapsed">
        <DockPanel LastChildFill="True">
          <Border DockPanel.Dock="Left" Width="32" Height="32" CornerRadius="16" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Center" Margin="0,0,12,0">
            <TextBlock Text="&#xE777;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource WarnFgBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <Button x:Name="PendingReboot" DockPanel.Dock="Right" Content="Redémarrer le poste" Style="{StaticResource PrimaryBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <Button x:Name="PendingLogoff" DockPanel.Dock="Right" Content="Se déconnecter" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <Button x:Name="PendingExplorer" DockPanel.Dock="Right" Content="Redémarrer l'Explorateur" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock x:Name="PendingTitle" FontWeight="SemiBold" Text="Redémarrage nécessaire"/>
            <TextBlock x:Name="PendingText" Style="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,1,0,0"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <StackPanel Grid.Row="3" Grid.Column="1">
      <!-- nouvelle version publiée sur GitHub (94-mise-a-jour.ps1) -->
      <Border x:Name="UpdBar" Background="{DynamicResource AccentSoftBrush}" CornerRadius="10" Padding="12,10,10,10" Margin="20,12,20,0" Visibility="Collapsed">
        <DockPanel LastChildFill="True">
          <Border DockPanel.Dock="Left" Width="32" Height="32" CornerRadius="16" Background="{DynamicResource AccentSoftBrush}" VerticalAlignment="Center" Margin="0,0,12,0">
            <TextBlock Text="&#xE896;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource HeadBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <Button x:Name="UpdLater" DockPanel.Dock="Right" Content="Plus tard" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <Button x:Name="UpdNotes" DockPanel.Dock="Right" Content="Nouveautés" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <Button x:Name="UpdGo" DockPanel.Dock="Right" Content="Mettre à jour" Style="{StaticResource PrimaryBtn}" Margin="6,0,0,0" VerticalAlignment="Center"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock x:Name="UpdText" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="UpdSub" Style="{StaticResource Muted}" TextTrimming="CharacterEllipsis" Margin="0,1,0,0" Text="Paramètres, historique et sauvegardes conservés ; l'application redémarre seule en quelques secondes."/>
          </StackPanel>
        </DockPanel>
      </Border>
      <!-- messages à lire ou à traiter (logiciels à mettre à jour, erreurs, redémarrage programmé, réglages modifiés hors de
           l'application) : lignes de New-NoticeRow ; ce qui tourne est dans le pied de page (Set-BgActivity) -->
      <Border x:Name="BgBar" Padding="20,12,20,0" Visibility="Collapsed">
        <StackPanel x:Name="BgList"/>
      </Border>
      </StackPanel>
      <Grid Grid.Row="4" Grid.Column="1" Margin="20,16,20,12">

        <!-- 2.0 b10 : page Maintenance selon la maquette validée : en-tête de page, Nettoyage (bloc « à libérer » et barres de
             taille) | Réparation (3 tuiles) + Disques et batterie, Dépannage en grille de cartes, Installation propre en bas -->
        <Grid x:Name="PageMaint" Visibility="Collapsed">
          <Grid.Resources>
            <Style x:Key="Chip" TargetType="Border">
              <Setter Property="CornerRadius" Value="10"/>
              <Setter Property="Padding" Value="9,2"/>
              <Setter Property="Margin" Value="0,0,12,0"/>
              <Setter Property="VerticalAlignment" Value="Center"/>
              <Setter Property="Background" Value="{DynamicResource BtnBrush}"/>
            </Style>
            <Style x:Key="ChipText" TargetType="TextBlock">
              <Setter Property="FontSize" Value="11.5"/>
              <Setter Property="Foreground" Value="{DynamicResource MutedBrush}"/>
              <Setter Property="TextWrapping" Value="NoWrap"/>
            </Style>
            <Style x:Key="RowIcon" TargetType="Border">
              <Setter Property="Width" Value="36"/>
              <Setter Property="Height" Value="36"/>
              <Setter Property="CornerRadius" Value="18"/>
              <Setter Property="VerticalAlignment" Value="Center"/>
              <Setter Property="Margin" Value="0,0,14,0"/>
              <Setter Property="Background" Value="{DynamicResource AccentSoftBrush}"/>
            </Style>
            <Style x:Key="RowGlyph" TargetType="TextBlock">
              <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
              <Setter Property="FontSize" Value="16"/>
              <Setter Property="HorizontalAlignment" Value="Center"/>
              <Setter Property="VerticalAlignment" Value="Center"/>
              <Setter Property="Foreground" Value="{DynamicResource HeadBrush}"/>
            </Style>
            <Style x:Key="DiskRow" TargetType="Border" BasedOn="{StaticResource HoverPlain}">
              <Setter Property="BorderBrush" Value="{DynamicResource LineBrush}"/>
              <Setter Property="BorderThickness" Value="0,1,0,0"/>
              <Setter Property="CornerRadius" Value="0"/>
              <Setter Property="Margin" Value="0"/>
            </Style>
            <Style x:Key="FixCard" TargetType="Border">
              <Setter Property="Background" Value="{DynamicResource PanelBrush}"/>
              <Setter Property="BorderBrush" Value="{DynamicResource LineBrush}"/>
              <Setter Property="BorderThickness" Value="1"/>
              <Setter Property="CornerRadius" Value="10"/>
              <Setter Property="Padding" Value="14,12"/>
              <Setter Property="Margin" Value="0,0,12,12"/>
            </Style>
          </Grid.Resources>
          <ScrollViewer VerticalScrollBarVisibility="Auto">
           <StackPanel>
            <!-- en-tête de page : titre, ce que fait la page, outils d'espace disque -->
            <DockPanel Margin="0,0,0,16" Tag="nocard">
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Bottom">
                <Button x:Name="SpaceBtn" Content="Analyser l&apos;espace" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,8,0" ToolTip="Taille des dossiers et fichiers d&apos;un volume ou d&apos;un dossier (vue arborescente)"/>
                <Button x:Name="DupBtn" Content="Fichiers en double" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,8,0" ToolTip="Fichiers au contenu identique sur un lecteur entier ou dans un dossier, à mettre à la corbeille"/>
                <Button x:Name="LeftBtn" Content="Restes de logiciels" Style="{StaticResource ActionBtn}" Padding="12,0" ToolTip="Dossiers, services et tâches planifiées laissés par des logiciels désinstallés"/>
              </StackPanel>
              <StackPanel Margin="0,0,16,0">
                <TextBlock Text="Maintenance" FontSize="24" FontWeight="SemiBold"/>
                <TextBlock Style="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,4,0,0" Text="Libérer de l&apos;espace, réparer Windows et débloquer ce qui ne marche plus. Chaque action est confirmée avant d&apos;être lancée."/>
              </StackPanel>
            </DockPanel>

            <Grid x:Name="MaintGrid">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="12"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <StackPanel x:Name="MaintLeft" Grid.Column="0">
                <Border Style="{StaticResource Panel}" Padding="18,14,18,12">
                  <StackPanel>
                    <!-- titre en premier dans l'arbre : clé de la carte « Maint|Nettoyage » (cartes masquées) inchangée -->
                    <DockPanel Margin="0,0,0,12">
                      <TextBlock Text="&#xE74D;" Style="{StaticResource CardIcon}" DockPanel.Dock="Left"/>
                      <TextBlock Text="Nettoyage" Style="{StaticResource Section}" DockPanel.Dock="Left"/>
                      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                        <TextBlock x:Name="CleanScanText" Style="{StaticResource Muted}" FontSize="12" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <Button x:Name="CleanRescan" Content="&#xE72C;" Style="{StaticResource IconBtn}" Width="30" Height="30" Margin="0,0,-6,0" ToolTip="Mesurer à nouveau"/>
                      </StackPanel>
                    </DockPanel>
                    <!-- bloc principal : espace libérable sans risque, barre du disque système, bouton du nettoyage sûr -->
                    <Border Background="{DynamicResource InputBrush}" CornerRadius="10" Padding="16,14" Margin="0,0,0,10">
                      <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <StackPanel Margin="0,0,16,0">
                          <TextBlock x:Name="CleanHeroSize" Text="..." FontSize="28" FontWeight="SemiBold"/>
                          <TextBlock Style="{StaticResource Muted}" TextWrapping="Wrap" Text="à libérer sans risque (corbeilles et Windows.old non touchés)"/>
                          <Grid x:Name="CleanDiskBar" Height="8" Margin="0,12,0,0" ClipToBounds="True">
                            <Border CornerRadius="4" Background="{DynamicResource LineBrush}"/>
                            <StackPanel Orientation="Horizontal">
                              <Border x:Name="CleanDiskUsed" Width="0" Background="{DynamicResource AccentBrush}" CornerRadius="4,0,0,4"/>
                              <Border x:Name="CleanDiskGain" Width="0" Background="{DynamicResource OkFgBrush}"/>
                            </StackPanel>
                          </Grid>
                          <TextBlock x:Name="CleanFree" Style="{StaticResource Muted}" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0"/>
                        </StackPanel>
                        <Button x:Name="CleanQuick" Grid.Column="1" Content="Nettoyer" Style="{StaticResource PrimaryBtn}" Height="40" Padding="18,0" VerticalAlignment="Center" IsEnabled="False" ToolTip="Fichiers temporaires, caches et journaux mesurés ; corbeilles, Windows.old, points de restauration et préchargement non touchés. Liste confirmée avant de nettoyer."/>
                      </Grid>
                    </Border>
                    <StackPanel x:Name="CleanTree"/>
                    <Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,1,0,0" Padding="0,10,0,0" Margin="0,6,0,0">
                      <DockPanel>
                        <TextBlock x:Name="CleanSel" Style="{StaticResource Muted}" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
                      </DockPanel>
                    </Border>
                  </StackPanel>
                </Border>
              </StackPanel>

              <StackPanel x:Name="MaintRight" Grid.Column="2">
                <Border Style="{StaticResource Panel}" Padding="18,14,18,14" Margin="0,0,0,12">
                  <StackPanel>
                    <DockPanel><TextBlock Text="&#xE90F;" Style="{StaticResource CardIcon}" DockPanel.Dock="Left"/><TextBlock Text="Réparation de Windows" Style="{StaticResource Section}"/></DockPanel>
                    <TextBlock TextWrapping="Wrap" Style="{StaticResource Muted}" Margin="26,2,0,0" Text="Plantages, gels, écrans bleus, mises à jour en échec"/>
                    <UniformGrid x:Name="RepairList" Columns="3" Margin="0,12,-8,0"/>
                    <DockPanel Margin="0,12,0,0">
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                        <Button x:Name="RepairScanBtn" Content="Analyser" Style="{StaticResource ActionBtn}" Margin="0,0,6,0" IsEnabled="False"/>
                        <Button x:Name="RepairFixBtn" Content="Réparer" Style="{StaticResource PrimaryBtn}" IsEnabled="False"/>
                      </StackPanel>
                      <StackPanel VerticalAlignment="Center" Margin="0,0,12,0">
                        <TextBlock x:Name="RepairStatus" Style="{StaticResource Muted}" FontSize="12.5" TextWrapping="Wrap"/>
                        <TextBlock x:Name="RepairLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap"/>
                      </StackPanel>
                    </DockPanel>
                  </StackPanel>
                </Border>

                <Border Style="{StaticResource Panel}" Padding="18,14,18,6" Margin="0,0,0,12">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,8"><TextBlock Text="&#xEDA2;" Style="{StaticResource CardIcon}" DockPanel.Dock="Left"/><TextBlock x:Name="DiskCardTitle" Text="Disques et batterie" Style="{StaticResource Section}"/></DockPanel>
                    <Border Style="{StaticResource DiskRow}">
                      <Grid Margin="0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <Border Style="{StaticResource RowIcon}"><TextBlock Text="&#xEDA2;" Style="{StaticResource RowGlyph}"/></Border>
                        <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,12,0">
                          <TextBlock TextWrapping="Wrap" Text="Santé des disques (SMART)" FontWeight="SemiBold"/>
                          <TextBlock TextWrapping="Wrap" Style="{StaticResource Muted}" Text="Santé, température, usure, heures de fonctionnement, erreurs"/>
                        </StackPanel>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                          <Border Style="{StaticResource Chip}"><TextBlock x:Name="SmartLast" Style="{StaticResource ChipText}"/></Border>
                          <Button x:Name="SmartBtn" Content="Analyser" Style="{StaticResource ActionBtn}"/>
                          <Button x:Name="SmartOpenBtn" Content="Ouvrir" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" IsEnabled="False" ToolTip="Dernier rapport SMART"/>
                        </StackPanel>
                      </Grid>
                    </Border>
                    <Border Style="{StaticResource DiskRow}">
                      <Grid Margin="0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <Border Style="{StaticResource RowIcon}"><TextBlock Text="&#xE945;" Style="{StaticResource RowGlyph}"/></Border>
                        <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,12,0">
                          <TextBlock TextWrapping="Wrap" Text="Optimisation du disque système" FontWeight="SemiBold"/>
                          <TextBlock TextWrapping="Wrap" x:Name="OptimizeStatus" Style="{StaticResource Muted}" Tag="TRIM sur SSD, défragmentation sur disque dur" Text="TRIM sur SSD, défragmentation sur disque dur"/>
                        </StackPanel>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                          <Border Style="{StaticResource Chip}"><TextBlock x:Name="OptimizeLast" Style="{StaticResource ChipText}"/></Border>
                          <Button x:Name="OptimizeBtn" Content="Optimiser" Style="{StaticResource ActionBtn}"/>
                        </StackPanel>
                      </Grid>
                    </Border>
                    <Border Style="{StaticResource DiskRow}">
                      <Grid Margin="0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <Border Style="{StaticResource RowIcon}"><TextBlock Text="&#xE83F;" Style="{StaticResource RowGlyph}"/></Border>
                        <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,12,0">
                          <TextBlock TextWrapping="Wrap" Text="Rapport de batterie" FontWeight="SemiBold"/>
                          <TextBlock TextWrapping="Wrap" Style="{StaticResource Muted}" Text="Capacité d&apos;origine et actuelle, usure, historique d&apos;utilisation"/>
                        </StackPanel>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                          <Border Style="{StaticResource Chip}"><TextBlock x:Name="BatteryLast" Style="{StaticResource ChipText}"/></Border>
                          <Button x:Name="BatteryBtn" Content="Générer" Style="{StaticResource ActionBtn}"/>
                          <Button x:Name="BatteryOpenBtn" Content="Ouvrir" Style="{StaticResource ActionBtn}" Margin="6,0,0,0" IsEnabled="False" ToolTip="Dernier rapport batterie"/>
                        </StackPanel>
                      </Grid>
                    </Border>
                  </StackPanel>
                </Border>
              </StackPanel>
            </Grid>

            <!-- Dépannage : un symptôme, un bouton ; cartes en grille (colonnes posées selon la largeur, 84-mise-en-page) -->
            <Border Style="{StaticResource Panel}" Background="Transparent" BorderThickness="0" Margin="0,16,0,0">
              <StackPanel>
                <WrapPanel Margin="0,0,0,10">
                  <TextBlock Text="Dépannage express" Style="{StaticResource Section}" Margin="0,0,12,0"/>
                  <TextBlock Style="{StaticResource Muted}" VerticalAlignment="Center" Text="Un symptôme, un bouton : chaque correctif est expliqué avant d&apos;être lancé"/>
                </WrapPanel>
                <UniformGrid x:Name="FixGrid" Columns="3" Margin="0,0,-12,0">
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE895;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Windows Update bloqué" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="WuResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Mises à jour bloquées ou en échec" Text="Mises à jour bloquées ou en échec"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Services, files BITS, DataStore, Download et catroot2 réinitialisés"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="WuResetBtn" DockPanel.Dock="Right" Content="Réparer" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="WuResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE774;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Tester la connexion" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="NetCheckStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Pas d&apos;accès réseau ou Internet" Text="Pas d&apos;accès réseau ou Internet"/>
                        <TextBlock x:Name="NetChainHint" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Carte, passerelle, DNS, domaine et Internet testés pas à pas"/>
                        <!-- 2.0 b18 : chaîne des étapes du dernier test (Show-NetChain) -->
                        <WrapPanel x:Name="NetChain" Margin="0,8,0,0" Visibility="Collapsed"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="NetCheckBtn" DockPanel.Dock="Right" Content="Tester" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="NetCheckLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE968;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Connexion en échec" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="NetResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Connexion ou résolution DNS en échec" Text="Connexion ou résolution DNS en échec"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Cache DNS vidé et Winsock réinitialisé (redémarrage requis)"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="NetResetBtn" DockPanel.Dock="Right" Content="Réparer" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="NetResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE719;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Microsoft Store" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="StoreResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Store bloqué ou téléchargements en échec" Text="Store bloqué ou téléchargements en échec"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Cache local de l&apos;utilisateur vidé"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="StoreResetBtn" DockPanel.Dock="Right" Content="Vider le cache" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="StoreResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE7F4;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Affichage figé" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="GpuResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Écran figé, artefacts ou scintillement" Text="Écran figé, artefacts ou scintillement"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Pilote de la carte graphique redémarré"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="GpuResetBtn" DockPanel.Dock="Right" Content="Relancer" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="GpuResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE749;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Impression bloquée" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="SpoolResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Documents coincés dans la file d&apos;attente" Text="Documents coincés dans la file d&apos;attente"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="File d&apos;attente vidée et service redémarré"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="SpoolResetBtn" DockPanel.Dock="Right" Content="Débloquer" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="SpoolResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE823;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Heure du poste" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="TimeSyncStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Heure décalée, erreurs de certificat ou d&apos;ouverture de session" Text="Heure décalée, erreurs de certificat ou d&apos;ouverture de session"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Heure resynchronisée sur le serveur de temps"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="TimeSyncBtn" DockPanel.Dock="Right" Content="Synchroniser" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="TimeSyncLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE713;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Stratégies de groupe" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="GpForceStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="GPO non appliquées ou récemment modifiées" Text="GPO non appliquées ou récemment modifiées"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Stratégies ordinateur et utilisateur réappliquées, puis bilan"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="GpForceBtn" DockPanel.Dock="Right" Content="Appliquer maintenant" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="GpForceLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                  <Border Style="{StaticResource FixCard}">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <Border Style="{StaticResource RowIcon}" Background="{DynamicResource WarnBgBrush}" VerticalAlignment="Top" Margin="0,0,12,0"><TextBlock Text="&#xE77B;" Style="{StaticResource RowGlyph}" Foreground="{DynamicResource WarnFgBrush}"/></Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock TextWrapping="Wrap" Text="Connexion Microsoft 365" FontWeight="SemiBold"/>
                        <TextBlock TextWrapping="Wrap" x:Name="AadResetStatus" Style="{StaticResource Muted}" FontSize="12.5" Margin="0,2,0,0" Tag="Connexion bloquée dans Outlook, Teams ou Office" Text="Connexion bloquée dans Outlook, Teams ou Office"/>
                        <TextBlock Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" Margin="0,6,0,0" Text="Caches de comptes et de jetons de l&apos;utilisateur supprimés"/>
                      </StackPanel>
                      <DockPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,12,0,0" VerticalAlignment="Bottom">
                        <Button x:Name="AadResetBtn" DockPanel.Dock="Right" Content="Réparer" Style="{StaticResource ActionBtn}" VerticalAlignment="Bottom"/>
                        <TextBlock x:Name="AadResetLast" Style="{StaticResource Muted}" FontSize="11.5" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      </DockPanel>
                    </Grid>
                  </Border>
                </UniformGrid>
              </StackPanel>
            </Border>

            <!-- Installation propre de Windows : carte posée par New-InstallCard (75-installation-reseau) -->
            <StackPanel x:Name="MaintFoot" Margin="0,0,0,8"/>
           </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- 2.0 b11 : onglets de réglages selon la maquette validée : en-tête de page, bilan des réglages et filtres
             (40b-bilan-reglages.ps1), cartes en 2 colonnes ; Système : point de restauration en pastille dans l'en-tête -->
        <Grid x:Name="PagePerf" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <DockPanel Margin="0,0,0,16" Tag="nocard">
                <Border x:Name="RestorePill" DockPanel.Dock="Right" CornerRadius="10" Padding="12,4,4,4" VerticalAlignment="Bottom" Background="{DynamicResource WarnBgBrush}" ToolTip="Point de restauration du lecteur système : conseillé avant d&apos;appliquer des réglages">
                  <StackPanel Orientation="Horizontal">
                    <TextBlock x:Name="RestoreLast" FontSize="12.5" FontWeight="SemiBold" Foreground="{DynamicResource WarnFgBrush}" VerticalAlignment="Center" Margin="0,0,10,0" Text="..."/>
                    <Button x:Name="PersoRestore" Content="Créer" Style="{StaticResource ActionBtn}" Height="28"/>
                    <Button x:Name="RestoreBack" Visibility="Collapsed" Content="Restaurer..." Style="{StaticResource ActionBtn}" Height="28" Margin="6,0,0,0" ToolTip="Revenir à un point de restauration existant (redémarrage)"/>
                  </StackPanel>
                </Border>
                <StackPanel Margin="0,0,16,0">
                  <TextBlock Text="Système" FontSize="24" FontWeight="SemiBold"/>
                  <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Performances, démarrage et mises à jour. Rien n&apos;est appliqué avant « Appliquer » ; les réglages d&apos;avant sont gardés en instantané (Paramètres &gt; Restauration des réglages)."/>
                </StackPanel>
              </DockPanel>
              <StackPanel x:Name="PerfTop" Tag="nocard"/>
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="12"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel x:Name="PerfLeft" Grid.Column="0"/>
                <StackPanel x:Name="PerfRight" Grid.Column="2"/>
              </Grid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <Grid x:Name="PageSecu" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <StackPanel Margin="0,0,0,16" Tag="nocard">
                <TextBlock Text="Sécurité" FontSize="24" FontWeight="SemiBold"/>
                <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Confidentialité, publicités et protections de Windows. Rien n&apos;est appliqué avant « Appliquer » ; les réglages d&apos;avant sont gardés en instantané (Paramètres &gt; Restauration des réglages)."/>
              </StackPanel>
              <StackPanel x:Name="SecuTop" Tag="nocard"/>
              <Grid x:Name="SecuGrid">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="12"/>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="12"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Grid.RowDefinitions>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <StackPanel x:Name="SecuLeft" Grid.Column="0"/>
                <StackPanel x:Name="SecuMid" Grid.Column="2"/>
                <StackPanel x:Name="SecuRight" Grid.Column="4"/>
              </Grid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <Grid x:Name="PagePerso" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <StackPanel Margin="0,0,0,16" Tag="nocard">
                <TextBlock Text="Personnalisation" FontSize="24" FontWeight="SemiBold"/>
                <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Menu Démarrer, barre des tâches, Explorateur, souris et presse-papiers. Rien n&apos;est appliqué avant « Appliquer » ; les réglages d&apos;avant sont gardés en instantané (Paramètres &gt; Restauration des réglages)."/>
              </StackPanel>
              <StackPanel x:Name="PersoTop" Tag="nocard"/>
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="12"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel x:Name="PersoLeft" Grid.Column="0"/>
                <StackPanel x:Name="PersoRight" Grid.Column="2"/>
              </Grid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- Périphériques : écrans, souris, clavier, Bluetooth (cartes construites à la 1re ouverture de l'onglet) -->
        <!-- 2.0 b12 : en-tête de page, Écrans pleine largeur (cadre, pas une colonne de cartes : ordres enregistrés inchangés),
             puis Son et Langues à gauche ; Souris, Clavier, Tests et Bluetooth à droite -->
        <Grid x:Name="PageHw" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <StackPanel Margin="0,0,0,16" Tag="nocard">
                <TextBlock Text="Périphériques" FontSize="24" FontWeight="SemiBold"/>
                <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Écrans, son, souris, clavier, langues et Bluetooth, réglés ici sans passer par les Paramètres de Windows."/>
              </StackPanel>
              <Border x:Name="HwWide"/>
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="12"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel x:Name="HwLeft" Grid.Column="0"/>
                <StackPanel x:Name="HwRight" Grid.Column="2"/>
              </Grid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <Grid x:Name="PageApps" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <!-- 2.0 b12 (maquette) : en-tête de page, puis les 4 vues en onglets segmentés (compteurs posés par 87a / 87b) -->
          <StackPanel Margin="0,0,0,12">
            <TextBlock Text="Applications" FontSize="24" FontWeight="SemiBold"/>
            <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Mettre à jour, désinstaller et installer les logiciels du poste (winget, Microsoft Store et installeurs), en silence et un par un."/>
            <Border Style="{StaticResource SegBox}" HorizontalAlignment="Left" Margin="0,14,0,0">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="AppsModeUpd" Style="{StaticResource SegBtn}" Padding="16,0"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE895;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock x:Name="AppsModeUpdTxt" Text="Mettre à jour" VerticalAlignment="Center"/></StackPanel></Button>
                <Button x:Name="AppsModeMine" Style="{StaticResource SegBtn}" Padding="16,0" Tag="on"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE8FD;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock x:Name="AppsModeMineTxt" Text="Mes applications" VerticalAlignment="Center"/></StackPanel></Button>
                <Button x:Name="AppsModeInst" Style="{StaticResource SegBtn}" Padding="16,0"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE896;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock Text="Installer" VerticalAlignment="Center"/></StackPanel></Button>
              </StackPanel>
            </Border>
          </StackPanel>
          <Grid x:Name="AppsInstView" Grid.Row="1" Visibility="Collapsed">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
            </Grid.RowDefinitions>
            <Border Style="{StaticResource Panel}" Padding="18,14" Margin="0,0,0,10">
              <StackPanel>
                <DockPanel LastChildFill="True">
                  <Button x:Name="AppsInstall" DockPanel.Dock="Right" Style="{StaticResource PrimaryBtn}" Height="36" MinWidth="200" Padding="16,0" FontSize="14" Content="Installer la sélection" IsEnabled="False"/>
                  <Button x:Name="AppsPortable" DockPanel.Dock="Right" Style="{StaticResource ActionBtn}" Height="36" Padding="14,0" Margin="0,0,8,0" FontSize="14" Content="Lancer sans installer" Visibility="Collapsed"/>
                  <Button x:Name="AppsClear" DockPanel.Dock="Right" Style="{StaticResource ActionBtn}" Height="36" Padding="14,0" Margin="0,0,8,0" Content="Tout désélectionner" Visibility="Collapsed"/>
                  <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="&#xE71D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="22" VerticalAlignment="Center" Foreground="{DynamicResource AccentBrush}" Margin="0,0,12,0"/>
                    <StackPanel VerticalAlignment="Center">
                      <TextBlock Text="Installer des applications" FontSize="18" FontWeight="SemiBold"/>
                      <TextBlock x:Name="AppsStatus" FontSize="12.5" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,2,0,0"/>
                    </StackPanel>
                  </StackPanel>
                </DockPanel>
                <DockPanel Margin="0,14,0,0">
                  <!-- même champ que les autres filtres (Services, Tâches, Journal) : modèle minimal, cadre 1,5, clic sur le cadre = saisie -->
                  <Border x:Name="AppsFindBox" DockPanel.Dock="Left" Width="260" Height="32" CornerRadius="16" BorderThickness="1.5" Margin="0,0,12,0" VerticalAlignment="Top" BorderBrush="{DynamicResource LineBrush}" Background="{DynamicResource BgBrush}" Cursor="IBeam">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
                      <TextBox x:Name="AppsFind" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13">
                        <TextBox.Template><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/></ControlTemplate></TextBox.Template>
                      </TextBox>
                      <TextBlock x:Name="AppsFindHint" Grid.Column="1" Text="Rechercher une application" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
                    </Grid>
                  </Border>
                  <WrapPanel x:Name="AppsChips" VerticalAlignment="Center"/>
                </DockPanel>
              </StackPanel>
            </Border>
            <ScrollViewer x:Name="AppsScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="AppsPanel" Margin="0,0,4,8"/>
            </ScrollViewer>
          </Grid>
          <Grid x:Name="AppsUpdHost" Grid.Row="1" Visibility="Collapsed"/>

        </Grid>

        <!-- Services Windows : tiers / Microsoft (éditeur du fichier du service), démarrer, arrêter, désactiver à l'unité -->
        <!-- Services et tâches planifiées : 2 vues de même présentation, choisies par les boutons du haut -->
        <Grid x:Name="PageSvc" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <!-- 2.0 b12 (maquette) : en-tête de page, Services / Tâches planifiées en onglets segmentés -->
          <StackPanel Margin="0,0,0,12">
            <TextBlock Text="Services et tâches" FontSize="24" FontWeight="SemiBold"/>
            <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Démarrer, arrêter ou désactiver les services et les tâches planifiées. Les éléments essentiels de Windows sont protégés."/>
            <Border Style="{StaticResource SegBox}" HorizontalAlignment="Left" Margin="0,14,0,0">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="SvcModeSvc" Style="{StaticResource SegBtn}" Padding="16,0" Tag="on">
                  <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE912;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock Text="Services" VerticalAlignment="Center"/></StackPanel>
                </Button>
                <Button x:Name="SvcModeTsk" Style="{StaticResource SegBtn}" Padding="16,0">
                  <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE823;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock Text="Tâches planifiées" VerticalAlignment="Center"/></StackPanel>
                </Button>
              </StackPanel>
            </Border>
          </StackPanel>
          <Grid x:Name="SvcView" Grid.Row="1">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <DockPanel Margin="0,0,0,10">
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                <Border x:Name="SvcFindBox" Width="240" Height="32" CornerRadius="16" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" VerticalAlignment="Center" Cursor="IBeam">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
                    <TextBox x:Name="SvcFind" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13">
                      <TextBox.Template><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/></ControlTemplate></TextBox.Template>
                    </TextBox>
                    <TextBlock x:Name="SvcFindHint" Grid.Column="1" Text="Rechercher un service" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
                  </Grid>
                </Border>
                <Button x:Name="SvcRefresh" Style="{StaticResource ActionBtn}" Height="32" Width="32" MinWidth="0" Padding="0" Margin="8,0,0,0" ToolTip="Relire l'état des services (F5)">
                  <TextBlock Text="&#xE72C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center"/>
                </Button>
              </StackPanel>
              <WrapPanel VerticalAlignment="Center">
                <Border Style="{StaticResource SegBox}" Margin="0,0,10,0">
                  <StackPanel Orientation="Horizontal">
                    <Button x:Name="SvcFAll" Style="{StaticResource SegBtn}" Tag="on" Content="Tous" ToolTip="Tous les services, quel que soit l'éditeur"/>
                    <Button x:Name="SvcFMs" Style="{StaticResource SegBtn}" Content="Microsoft" ToolTip="Services de Windows et des logiciels Microsoft (éditeur du fichier du service : Microsoft)"/>
                    <Button x:Name="SvcFOther" Style="{StaticResource SegBtn}" Content="Autres éditeurs" ToolTip="Services installés par les logiciels et pilotes (éditeur du fichier du service autre que Microsoft)"/>
                  </StackPanel>
                </Border>
                <Button x:Name="SvcFRun" Style="{StaticResource ActionBtn}" Padding="12,0" Content="En cours"
                        ToolTip="Afficher seulement les services démarrés"/>
              </WrapPanel>
            </DockPanel>
            <Border Grid.Row="1" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="10">
              <Grid>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                <Grid x:Name="SvcHead" Margin="14,8,28,6">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="120"/><ColumnDefinition Width="160"/><ColumnDefinition Width="190"/><ColumnDefinition Width="206"/></Grid.ColumnDefinitions>
                  <TextBlock Text="SERVICE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="1" Text="ÉTAT" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="2" Text="DÉMARRAGE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="3" Text="ÉDITEUR" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                </Grid>
                <Border Grid.Row="1" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
                <ScrollViewer x:Name="SvcScroll" Grid.Row="1" VerticalScrollBarVisibility="Visible" Focusable="False"><StackPanel x:Name="SvcList" Margin="4"/></ScrollViewer>
                <TextBlock x:Name="SvcEmpty" Grid.Row="1" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{DynamicResource MutedBrush}" FontSize="14" TextWrapping="Wrap" TextAlignment="Center" MaxWidth="460" Text="Lecture des services..."/>
              </Grid>
            </Border>
            <DockPanel Grid.Row="2" Margin="0,10,0,0">
              <ProgressBar x:Name="SvcProg" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
              <TextBlock x:Name="SvcStatus" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
          </Grid>
          <Grid x:Name="TskView" Grid.Row="1" Visibility="Collapsed">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <DockPanel Margin="0,0,0,10">
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                <Border x:Name="TskFindBox" Width="240" Height="32" CornerRadius="16" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" VerticalAlignment="Center" Cursor="IBeam">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
                    <TextBox x:Name="TskFind" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13">
                      <TextBox.Template><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/></ControlTemplate></TextBox.Template>
                    </TextBox>
                    <TextBlock x:Name="TskFindHint" Grid.Column="1" Text="Rechercher une tâche" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
                  </Grid>
                </Border>
                <Button x:Name="TskRestore" Style="{StaticResource ActionBtn}" Height="32" Padding="12,0" Margin="8,0,0,0" Visibility="Collapsed" Content="Tâches supprimées"
                        ToolTip="Tâches supprimées depuis l'application : copie gardée, restaurables ici"/>
                <Button x:Name="TskRefresh" Style="{StaticResource ActionBtn}" Height="32" Width="32" MinWidth="0" Padding="0" Margin="8,0,0,0" ToolTip="Relire les tâches planifiées (F5)">
                  <TextBlock Text="&#xE72C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center"/>
                </Button>
              </StackPanel>
              <WrapPanel VerticalAlignment="Center">
                <Border Style="{StaticResource SegBox}" Margin="0,0,10,0">
                  <StackPanel Orientation="Horizontal">
                    <Button x:Name="TskFAll" Style="{StaticResource SegBtn}" Tag="on" Content="Toutes" ToolTip="Toutes les tâches, quel que soit l'éditeur"/>
                    <Button x:Name="TskFMs" Style="{StaticResource SegBtn}" Content="Microsoft" ToolTip="Tâches de Windows et des logiciels Microsoft (dossier \Microsoft du Planificateur)"/>
                    <Button x:Name="TskFOther" Style="{StaticResource SegBtn}" Content="Autres éditeurs" ToolTip="Tâches créées par les logiciels installés (hors dossier \Microsoft du Planificateur)"/>
                  </StackPanel>
                </Border>
                <Button x:Name="TskFRun" Style="{StaticResource ActionBtn}" Padding="12,0" Content="Activées"
                        ToolTip="Masquer les tâches désactivées"/>
              </WrapPanel>
            </DockPanel>
            <Border Grid.Row="1" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="10">
              <Grid>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                <Grid x:Name="TskHead" Margin="14,8,28,6">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="120"/><ColumnDefinition Width="160"/><ColumnDefinition Width="190"/><ColumnDefinition Width="206"/></Grid.ColumnDefinitions>
                  <TextBlock Text="TÂCHE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="1" Text="ÉTAT" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="2" Text="DERNIÈRE EXÉCUTION" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                  <TextBlock Grid.Column="3" Text="PROCHAINE EXÉCUTION" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
                </Grid>
                <Border Grid.Row="1" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
                <ScrollViewer x:Name="TskScroll" Grid.Row="1" VerticalScrollBarVisibility="Visible" Focusable="False"><StackPanel x:Name="TskList" Margin="4"/></ScrollViewer>
                <TextBlock x:Name="TskEmpty" Grid.Row="1" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{DynamicResource MutedBrush}" FontSize="14" TextWrapping="Wrap" TextAlignment="Center" MaxWidth="460" Text="Lecture des tâches planifiées..."/>
              </Grid>
            </Border>
            <DockPanel Grid.Row="2" Margin="0,10,0,0">
              <ProgressBar x:Name="TskProg" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
              <TextBlock x:Name="TskStatus" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
          </Grid>
        </Grid>


        <Grid x:Name="PageNet" Visibility="Collapsed">
          <!-- 2.0 : colonne de gauche proportionnelle (avant : 400 px fixes, libellés coupés sur 6 lignes) ; outils du
               Terminal sous son titre (avant : à sa droite, titre écrasé quand la page est étroite) -->
          <!-- 2.0 b12 (maquette) : en-tête de page au-dessus des 2 colonnes -->
          <Grid.ColumnDefinitions><ColumnDefinition Width="*" MinWidth="380" MaxWidth="600"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*" MinWidth="360"/></Grid.ColumnDefinitions>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.ColumnSpan="3" Margin="0,0,0,16" Tag="nocard">
            <TextBlock Text="Réseau" FontSize="24" FontWeight="SemiBold"/>
            <TextBlock Style="{StaticResource Muted}" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0" Text="Tester, diagnostiquer et réparer la connexion ; commandes en administrateur dans le terminal."/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="NetLeft"/></ScrollViewer>
          <Border Grid.Row="1" Grid.Column="2" Style="{StaticResource Panel}" Padding="18,16,18,16">
            <Grid>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <StackPanel Margin="0,0,0,10">
                <StackPanel VerticalAlignment="Center">
                  <DockPanel><TextBlock Text="&#xE756;" Style="{StaticResource CardIcon}" DockPanel.Dock="Left"/><TextBlock Text="Terminal" Style="{StaticResource Section}"/></DockPanel>
                  <TextBlock Style="{StaticResource Muted}" Margin="30,2,0,0" TextWrapping="Wrap" Text="Commandes exécutées en administrateur sur ce poste"/>
                </StackPanel>
                <WrapPanel Margin="0,12,0,0">
                  <Border Style="{StaticResource SegBox}" Margin="0,0,16,4">
                    <StackPanel Orientation="Horizontal">
                      <Button x:Name="ShellPs" Style="{StaticResource SegBtn}" Tag="on" Content="PowerShell"/>
                      <Button x:Name="ShellCmd" Style="{StaticResource SegBtn}" Content="CMD"/>
                    </StackPanel>
                  </Border>
                  <Button x:Name="ShellStop" MinWidth="0" Style="{StaticResource WarnBtn}" Padding="12,0" Margin="0,0,6,4" Content="Arrêter" IsEnabled="False"/>
                  <Button x:Name="ShellClear" MinWidth="0" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,0,4" Content="Effacer"/>
                </WrapPanel>
              </StackPanel>
              <TextBox x:Name="ShellOut" Grid.Row="1" IsReadOnly="True" FontFamily="Consolas" FontSize="13" Padding="10,8" TextWrapping="NoWrap"
                       VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" BorderBrush="{DynamicResource LineBrush}"/>
              <DockPanel Grid.Row="2" Margin="0,10,0,0">
                <Button x:Name="ShellRun" DockPanel.Dock="Right" Style="{StaticResource PrimaryBtn}" Padding="16,0" Margin="8,0,0,0" Content="Exécuter"/>
                <TextBlock x:Name="ShellPrompt" DockPanel.Dock="Left" FontFamily="Consolas" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource MutedBrush}" Text="PS&gt;"/>
                <TextBox x:Name="ShellIn" FontFamily="Consolas" FontSize="13" Height="32" Padding="8,0" VerticalContentAlignment="Center"
                         Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" BorderBrush="{DynamicResource LineBrush}" CaretBrush="{DynamicResource FgBrush}"/>
              </DockPanel>
            </Grid>
          </Border>
        </Grid>

        <Grid x:Name="PageLog" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Border Grid.Row="1" Style="{StaticResource Panel}" Padding="16,12" Margin="0,0,0,10">
            <DockPanel>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="HistoryBtn" Content="Historique du poste" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0" ToolTip="Toutes les actions faites par l'application sur ce poste, jour par jour"/>
                <Button x:Name="OpenLogDir" Content="Dossier des journaux" Style="{StaticResource ActionBtn}" Margin="0,0,8,0"/>
                <Border Width="1" Height="22" Margin="4,0,12,0" Background="{DynamicResource LineBrush}" VerticalAlignment="Center"/>
                <Button x:Name="LogPurgeOld" Content="Supprimer les journaux de plus de 30 jours" Style="{StaticResource ActionBtn}" Visibility="Collapsed"/>
                <Button x:Name="LogPurgeAll" Content="Supprimer tous les journaux" Style="{StaticResource WarnBtn}" Visibility="Collapsed"/>
                <Button x:Name="LogPurgeMenu" Content="Supprimer des journaux..." Style="{StaticResource ActionBtn}" ToolTip="Anciens journaux ou tous les journaux et rapports"/>
              </StackPanel>
              <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
                <DockPanel><TextBlock Text="&#xE81C;" Style="{StaticResource CardIcon}" DockPanel.Dock="Left"/><TextBlock Text="Journal de la session" Style="{StaticResource Section}"/></DockPanel>
                <TextBlock x:Name="LogStats" Style="{StaticResource Muted}" Margin="30,2,0,0" TextWrapping="Wrap"/>
              </StackPanel>
            </DockPanel>
          </Border>
          <!-- filtre du journal : niveau (tout / erreurs / avertissements et erreurs) et texte -->
          <!-- 2.0 : recherche placée en premier (toujours entière), filtres repliés sur 2 lignes si la page est étroite -->
          <DockPanel Grid.Row="2" Margin="0,0,0,8">
            <Border x:Name="LogFindBox" DockPanel.Dock="Right" Width="260" Height="32" CornerRadius="16" VerticalAlignment="Top" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" Cursor="IBeam">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
                <TextBox x:Name="LogFind" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13">
                  <TextBox.Template><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/></ControlTemplate></TextBox.Template>
                </TextBox>
                <TextBlock x:Name="LogFindHint" Grid.Column="1" Text="Rechercher dans le journal" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
              </Grid>
            </Border>
            <WrapPanel DockPanel.Dock="Left" VerticalAlignment="Center">
              <Button x:Name="LogFAll" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,6,0" Tag="on" Content="Tout"/>
              <Button x:Name="LogFWarn" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,6,0" Content="Avertissements"/>
              <Button x:Name="LogFErr" Style="{StaticResource ActionBtn}" Padding="12,0" Margin="0,0,6,0" Content="Erreurs"/>
              <CheckBox x:Name="LogFApp" Style="{StaticResource TaskCheck}" Content="Messages de l'application" IsChecked="True" Margin="14,0,0,0" VerticalAlignment="Center"
                        ToolTip="Démarrage, affichage, paramètres de l'application, actualisations : décocher pour ne garder que les actions sur le poste"/>
              <!-- zoom du texte du journal : à gauche de la barre, donc jamais masqué quelle que soit la largeur de la fenêtre -->
              <Border Margin="18,0,0,0" Height="32" Padding="2,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center"
                      ToolTip="Taille du texte du journal (70 à 200 %) : Ctrl + molette ou Ctrl + / Ctrl - sur la zone, clic sur le pourcentage ou Ctrl + 0 pour revenir à 100 %">
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="LogZoomOut" Style="{StaticResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
                  <TextBlock x:Name="LogZoomTxt" Style="{StaticResource Muted}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
                  <Button x:Name="LogZoomIn" Style="{StaticResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
                </StackPanel>
              </Border>
            </WrapPanel>
            <TextBlock x:Name="LogFilterInfo" Style="{StaticResource Muted}" FontSize="12" VerticalAlignment="Center" Margin="12,0,12,0" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
          <!-- lignes colorées par niveau (heure, niveau, message) ; sélection et copie possibles -->
          <Border Grid.Row="3" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8">
            <Grid>
              <RichTextBox x:Name="LogBox" IsReadOnly="True" IsReadOnlyCaretVisible="False" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}"
                           FontFamily="Segoe UI" FontSize="13" Padding="12,10" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"
                           SelectionBrush="{DynamicResource SelBrush}" CaretBrush="{DynamicResource FgBrush}">
                <FlowDocument PagePadding="0" FontFamily="Segoe UI" FontSize="13"/>
              </RichTextBox>
              <TextBlock x:Name="LogEmpty" Style="{StaticResource Muted}" FontSize="13" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" Visibility="Collapsed" IsHitTestVisible="False"/>
            </Grid>
          </Border>
        </Grid>

        <ScrollViewer x:Name="PageSettings" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
          <StackPanel x:Name="SettingsPanel" MaxWidth="1400" HorizontalAlignment="Stretch"/>
        </ScrollViewer>

        <Grid x:Name="PageInfo">
          <ScrollViewer x:Name="InfoScroll" VerticalScrollBarVisibility="Auto">
           <StackPanel>
            <!-- 2.0 : fiche du poste et verdict (colonnes posées par le code), puis moniteur d'activité : 4 cartes -->
            <Grid x:Name="HeroGrid" Margin="0,0,0,12" Tag="nocard"/>
            <Grid x:Name="ActGrid" Tag="nocard"/>
            <Grid x:Name="InfoGrid">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="12"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="12"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <StackPanel x:Name="InfoLeft" Grid.Column="0"/>
              <StackPanel x:Name="InfoMid" Grid.Column="2"/>
              <StackPanel x:Name="InfoRight" Grid.Column="4"/>
            </Grid>
           </StackPanel>
          </ScrollViewer>
        </Grid>
      </Grid>

      <Grid x:Name="Footer" Grid.Row="5" Grid.Column="1" Background="{DynamicResource BgBrush}" MinHeight="58">
        <!-- 2.0 b34 : 2e rangée = opérations en arrière-plan (analyse antivirus, BitLocker, DNS, file d'attente : 95-activites),
             au même endroit que l'avancement des tâches (avant : bandeau du haut) -->
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Button x:Name="RunBtn" Grid.Column="0" Content="Appliquer la sélection" Style="{StaticResource PrimaryBtn}" MinWidth="220" Margin="14,10,8,10" IsEnabled="False"/>
        <Button x:Name="UndoSelBtn" Grid.Column="1" Content="Annuler les changements" Style="{StaticResource ActionBtn}" Margin="0,10,8,10" Visibility="Collapsed"
                ToolTip="Remettre chaque réglage préparé à sa valeur actuelle (rien n'a encore été appliqué)"/>
        <Button x:Name="StopBtn" Grid.Column="2" Content="Interrompre" Style="{StaticResource ActionBtn}" Margin="0,10,8,10" IsEnabled="False"/>
        <CheckBox x:Name="AutoReboot" Grid.Column="3" Style="{StaticResource TaskCheck}" Content="Redémarrer à la fin si nécessaire" VerticalAlignment="Center" Margin="8,0,8,0" Visibility="Collapsed"
                  ToolTip="Si une tâche demande un redémarrage (mises à jour, réinitialisation réseau...), le poste redémarre 2 minutes après la fin, sans question. Annulable depuis le bandeau du compte à rebours, en haut de la fenêtre."/>
        <Border Grid.ColumnSpan="6" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
        <TextBlock x:Name="SelHint" Grid.Column="4" VerticalAlignment="Center" Margin="10,0,16,0" TextTrimming="CharacterEllipsis" Visibility="Collapsed"/>
        <StackPanel x:Name="FooterStatus" Grid.Column="4" VerticalAlignment="Center" Margin="10,12,16,12">
          <TextBlock x:Name="StatusText" Text="Prêt" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap"/>
          <ProgressBar x:Name="ProgressBar" Height="6" Margin="0,6,0,0" Minimum="0" Maximum="100" Value="0"
                       Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource LineBrush}" BorderThickness="0"/>
        </StackPanel>
        <Button x:Name="FooterClose" Grid.Column="5" Content="&#xE711;" Style="{StaticResource IconBtn}" Width="32" Height="32" Margin="0,0,12,0" ToolTip="Fermer" Visibility="Collapsed"/>
        <StackPanel x:Name="FooterActs" Grid.Row="1" Grid.ColumnSpan="6" VerticalAlignment="Center" Margin="20,0,12,0"/>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

